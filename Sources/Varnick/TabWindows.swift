import AppKit
import Carbon
import Combine
import SwiftUI
import VarnickPeer

// Tab windows (option 01 of `tabs-tied-to-one-window`, slice 1): windows of Varnick's on any display
// that hold tabs and nothing else, each with a strip of its own. They float, and show and hide together as one Space. Since slice (d) of option 06 there is no panel: every tab is in
// a window, and the stage (`LauncherModel.stageSurface`) stands for no window. Where-it-breaks.md, Windows, has the rules a change here must keep.

/// Whether Varnick is shown: its windows (and the overlay) are ordered in, whichever has the keyboard, which another app may. The one state every reader of "Varnick is up" reads
/// (the board's and Resources' tickers, the show/hide toggle, the windows ⌘` cycles); kept by `AppDelegate.bringToFront` and `orderOutSpace`, and not derived from any window.
@MainActor
enum VarnickShown {
    static var isUp = false
}

/// A tab window, or the stage, seen as what shows a tab: the tab it shows and the strip of the tabs it holds. The model keeps one list of tabs (`LauncherModel.tabs`);
/// `ClaudeTab.windowID` says which surface a tab is in.
@MainActor
final class TabSurface: ObservableObject {
    /// A tab window's id, saved (`SessionStore.State.windows`); nil is the stage: no window, which holds no tab, shows nothing and is never ordered in. Where an overlay goes over the
    /// main display, and what the keyboard is "in" when no window of Varnick's has it.
    let id: UUID?
    var isStage: Bool { id == nil }
    /// The Space a tab window is in (option 06 of `tabs-tied-to-one-window`), saved with it; nil for the stage. Set when the surface is made and when the window is moved to another Space. Published so the window's strip follows a move (`Spaces.stripWord`).
    @Published var space: UUID?
    /// A line the window says for a few seconds (a close it refused, and why), under its tab.
    @Published var note: String?
    /// The tab on screen here. Nothing sets it but `LauncherModel.activate`, the model's own surface changes (a tab moved or ended) and a restore: that is the
    /// invariant: the `didSet` below works the strip out again, so it never lags the tab on screen (where-it-breaks, Windows). The stage's is always nil.
    @Published var shown: ClaudeTab? { didSet { strip.refresh() } }
    let strip = TabStrip()
    /// The window is the key window (`LauncherModel.refreshKeyMarks`): it is drawn marked, and the other windows quiet (`KeyEdge`, `surfaceHasKeyboard`).
    @Published var hasKeyboard = false
    /// Counted up when ⌘` or a crossing key moves the keyboard here: the edge pulses once (`KeyEdge`).
    @Published var pulseToken = 0
    /// The window, for a tab window; held here so it lives as long as the surface does. Nil until `LauncherModel.openRestoredWindows` or a move makes it.
    var window: TabWindow? { didSet { refreshTitle() } }
    /// Where the window wants to be (`TabWindowPlacement`), kept when its display goes and worked out again when the displays change.
    var wanted = TabWindowPlacement.Wanted(displayID: nil, displayName: nil)
    /// The window waits on the main display for its own to come back.
    var displaced = false
    /// The window ⌘⇧N made, until it holds a tab (`LauncherModel.newWindow`): while it holds none it is not saved, and it closes with the launcher.
    var isNew = false
    /// Where the keyboard was when ⌘⇧N made this window, and goes back to if it closes unfilled.
    weak var cameFrom: TabSurface?
    /// The panes' width as the view last reported it, for what needs the room (a page's window).
    var paneWidth = LauncherModel.panelWidth

    init(id: UUID?) {
        self.id = id
        strip.surface = self
    }

    /// Names the window to the system (Accessibility, Mission Control, any list of windows): the shown tab's name, else "Varnick". No title bar draws it (the windows are `.borderless`).
    func refreshTitle() {
        let title = shown.map { $0.name ?? $0.focused.label } ?? "Varnick"
        if let window, window.title != title { window.title = title }
    }
}

/// A tab window: a floating, non-activating panel (a level below the overlay's), borderless, rounded and resizable. It is shown and hidden with the others as one Space
/// (`AppDelegate.show`, `hide`), and hides nothing of its own when the keyboard leaves it.
final class TabWindow: NSPanel {
    weak var surface: TabSurface?
    static let minimumSize = NSSize(width: 480, height: 260)

    init(contentView: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        self.contentView = contentView
        minSize = Self.minimumSize
        // Held by its surface, never freed by its own close.
        isReleasedWhenClosed = false
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        // A split's divider reads the pointer in the event monitor (`DividerGrab`), which needs the moves.
        acceptsMouseMovedEvents = true
        isMovableByWindowBackground = false
        title = "Varnick"
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// A borderless window reports no subrole a window manager moves and resizes: present as a standard window, as the panel does, so Rectangle and the like can.
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .standardWindow }

    /// Runs `work`, and gives the keyboard back if it took it (making a Chromium page does: where-it-breaks, Chromium).
    func stayingOpen<T>(_ work: () -> T) -> T {
        let wasKey = isKeyWindow
        defer { if wasKey, !isKeyWindow, NSApp.isActive { makeKey() } }
        return work()
    }
}

/// What tab windows tell the model: where they were put, and that they have the keyboard.
@MainActor
final class TabWindowDelegate: NSObject, NSWindowDelegate {
    weak var model: LauncherModel?

    private func surface(_ note: Notification) -> TabSurface? { (note.object as? TabWindow)?.surface }

    func windowDidMove(_ note: Notification) { if let s = surface(note) { model?.frameChanged(of: s) } }
    func windowDidResize(_ note: Notification) { if let s = surface(note) { model?.frameChanged(of: s) } }
    /// The window that has the keyboard is the one a show gives it back to; the Space stays up while another app is frontmost, so a window can be clicked there, and
    /// the app is made active, as the panel does.
    func windowDidBecomeKey(_ note: Notification) {
        guard let surface = surface(note) else { return }
        model?.lastKeyed = surface
        model?.spaceWindowBecameKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// A divider's highlight and cursor go with the keyboard (`DividerGrab`).
    func windowDidResignKey(_ note: Notification) {
        surface(note)?.shown?.dividers.release()
    }
}

// MARK: - Views

private struct SurfaceHasKeyboardKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Whether the window the view is in has the keyboard: the strip's tabs and the pane focus ring are drawn in the accent there, and in grey elsewhere. True where nothing says
    /// (a view outside a window's tab view), so those look as they always did.
    var surfaceHasKeyboard: Bool {
        get { self[SurfaceHasKeyboardKey.self] }
        set { self[SurfaceHasKeyboardKey.self] = newValue }
    }
}

/// A window's edge: the accent, 2 pt, while it has the keyboard; the hairline it always had otherwise. A brief wider band of the accent fades from it when the keyboard was just
/// moved here (`TabSurface.pulseToken`), unless Reduce Motion is on.
struct KeyEdge: View {
    @ObservedObject var surface: TabSurface
    @State private var pulse = 0.0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .strokeBorder(surface.hasKeyboard ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: surface.hasKeyboard ? 2 : 1)
            RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 7)
                .opacity(pulse)
        }
        .allowsHitTesting(false)
        .onChange(of: surface.pulseToken) { _, _ in
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            pulse = 0.55
            // A turn later, or the two assignments are one change and nothing is drawn.
            DispatchQueue.main.async { withAnimation(.easeOut(duration: 0.5)) { pulse = 0 } }
        }
    }
}

/// What a tab window shows: the tab on screen with the header's strip and pills, the panes and the file tree, as the panel's tab view does; or its empty state.
struct TabWindowView: View {
    @ObservedObject var model: LauncherModel
    @ObservedObject var surface: TabSurface

    var body: some View {
        Group {
            if let tab = surface.shown {
                ClaudePane(model: model, tab: tab, surface: surface)
            } else {
                EmptyTabWindow(model: model, surface: surface)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background {
            ZStack {
                VisualEffect()
                Color(nsColor: .windowBackgroundColor).opacity(0.72)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
        .overlay { KeyEdge(surface: surface) }
        .overlay(alignment: .bottom) {
            if let note = surface.note {
                Text(note)
                    .font(.system(size: 13))
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
                    .padding(.bottom, 14)
                    .transition(.opacity)
            }
        }
    }
}

/// A window whose last tab closed stays open with one line saying how to fill it.
struct EmptyTabWindow: View {
    @ObservedObject var model: LauncherModel
    let surface: TabSurface

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer()
                WindowCloseButton(model: model, surface: surface)
            }
            .padding(.horizontal, 10)
            .frame(height: LauncherModel.claudeHeaderHeight)
            .background(WindowDragArea())
            Theme.hairline.frame(height: 1)
            if let problem = model.saveProblem { UnsavedBar(reason: problem) }
            VStack(spacing: 10) {
                Text("No tabs in this window").font(.system(size: 13, weight: .medium))
                HStack(spacing: 14) {
                    ShortcutHint(label: "Start a session here", action: .backToSearch)
                    // The End session key, which closes a window with no tab (`AppDelegate.perform`).
                    ShortcutHint(label: "Close this window", action: .endPane)
                }
                .font(.system(size: 11))
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// The header's button in a tab window: closes the window, and its tabs go to the previous window of its Space (ends nothing).
struct WindowCloseButton: View {
    @ObservedObject var model: LauncherModel
    let surface: TabSurface
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        Button { model.closeWindow(surface) } label: {
            Image(systemName: "xmark.rectangle")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Close this window: its tabs go to the previous window of its Space and nothing ends (the Space's last window closes only when it holds none)" + (settings.combo(.closeTabWindow).map { " (\($0.label))" } ?? ""))
    }
}

// MARK: - The move picker

/// Where a tab or a pane can be moved to.
enum MoveTarget: Equatable {
    case newWindow(TabWindowPlacement.Display)
    case window(TabSurface)
    /// A pane's: another tab, beside or below its focused pane.
    case tab(ClaudeTab)
    /// A pane's: a tab of its own in a window.
    case newTab(TabSurface)
    // The drag's (`PaneDragAcross.swift`), which the picker never lists:
    /// A pane's: another tab, at the place a drop on one of its panes says (an edge, the centre, a band).
    case place(ClaudeTab, PaneMove.Place)
    /// A pane's: a tab of its own in a window, at a place among all the tabs.
    case newTabAt(TabSurface, gap: Int)
    /// A pane's: a tab of its own in a new window where it was let go.
    case newWindowAt(TabWindowPlacement.Wanted)

    static func == (lhs: MoveTarget, rhs: MoveTarget) -> Bool {
        switch (lhs, rhs) {
        case (.newWindow(let a), .newWindow(let b)): a == b
        case (.window(let a), .window(let b)): a === b
        case (.tab(let a), .tab(let b)): a === b
        case (.newTab(let a), .newTab(let b)): a === b
        case (.place(let a, let p), .place(let b, let q)): a === b && p == q
        case (.newTabAt(let a, let i), .newTabAt(let b, let j)): a === b && i == j
        case (.newWindowAt(let a), .newWindowAt(let b)): a == b
        default: false
        }
    }
}

/// One row of the move picker.
struct MoveRow {
    let target: MoveTarget
    let title: String
    let detail: String
    /// Why choosing the row does nothing (another machine controls the tab): shown in place of the detail, and choosing it beeps.
    var refusal: String?
}

/// The picker Move tab to a window or Move pane opens over the tab (the shortcut as bound): a list of where to move it, built like the split picker, an overlay and never a window.
/// One state for both, so every guard that holds back keys, dividers, drags, Panel access and the window-focus keys while the one is up holds for the other.
struct MovePicker {
    /// What the picker moves: the whole tab it is over, or that tab's focused pane.
    enum Subject {
        case tab
        case pane(ClaudeSession)
    }

    let tab: ClaudeTab
    var subject = Subject.tab
    let targets: [MoveRow]

    var pane: ClaudeSession? { if case .pane(let pane) = subject { pane } else { nil } }
}

struct MovePickerView: View {
    @ObservedObject var model: LauncherModel
    let picker: MovePicker

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "macwindow.on.rectangle").foregroundStyle(.secondary)
                Text(picker.pane == nil ? "Move this tab to…" : "Move this pane to…").font(.system(size: 13, weight: .semibold))
            }
            // A pane's list holds every tab and window: it scrolls past a screenful and follows the selection.
            if picker.targets.count > Self.visibleRows {
                ScrollViewReader { proxy in
                    ScrollView(.vertical) { list }
                        .frame(height: Self.rowHeight * CGFloat(Self.visibleRows))
                        .onChange(of: model.moveSelection) { _, now in proxy.scrollTo(now) }
                }
            } else {
                list
            }
            HStack(spacing: 12) {
                if picker.pane == nil {
                    KeyHint(label: "Move", keys: ["↩"])
                } else {
                    KeyHint(label: "Beside", keys: ["↩"])
                    KeyHint(label: "Below", keys: ["⇧", "↩"])
                }
                KeyHint(label: "Cancel", keys: ["esc"])
            }
            .font(.system(size: 11))
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }

    private var list: some View {
        VStack(spacing: 2) {
            ForEach(Array(picker.targets.enumerated()), id: \.offset) { i, item in
                Button { model.finishMove(item) } label: {
                    HStack(spacing: 8) {
                        Text(i < 9 ? "\(i + 1)" : " ")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Theme.tileFill, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                                .foregroundStyle(item.refusal == nil ? .primary : .secondary)
                            if let detail = item.refusal ?? (item.detail.isEmpty ? nil : item.detail) {
                                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(width: 360, alignment: .leading)
                    .background(i == model.moveSelection ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .id(i)
            }
        }
    }

    private static let visibleRows = 9
    /// A row's height with its detail line: 5 pt above and below, 12.5 pt and 11 pt text, 1 pt between, 2 pt between rows.
    private static let rowHeight: CGFloat = 40
}

// MARK: - The model's side

extension LauncherModel {
    // MARK: Which surface

    var windowIDs: Set<UUID> { Set(windowSurfaces.compactMap(\.id)) }

    /// The windows' surfaces. The stage holds no tab and shows nothing, so no list of surfaces has it.
    var surfaces: [TabSurface] { windowSurfaces }

    /// The surface of the window the keyboard is in. The stage when no window of Varnick's is key: every shortcut acts on the key window's tab (where-it-breaks, Windows). With an
    /// overlay key, the window it is over: the keyboard goes back there.
    var keySurface: TabSurface {
        if NSApp.keyWindow is SearchOverlayWindow, let over = overlaySurface { return over }
        return (NSApp.keyWindow as? TabWindow)?.surface ?? stageSurface
    }

    /// The surface a window of Varnick's is: a tab window's. Nil for any other window (the overlay, Settings' pickers, a dialog).
    func surface(for window: NSWindow?) -> TabSurface? {
        (window as? TabWindow)?.surface
    }

    /// The surface a tab is in. The stage for a tab with no window: only a run of an automation nobody has opened, which is homed when it is shown (`home(_:)`).
    func surface(of tab: ClaudeTab) -> TabSurface {
        guard let id = WindowTabs.owner(of: tab.windowID, windows: windowIDs) else { return stageSurface }
        return windowSurfaces.first { $0.id == id } ?? stageSurface
    }

    /// The tabs a surface lists, in the one order of all the tabs (`WindowTabs.listed`).
    func tabs(in surface: TabSurface) -> [ClaudeTab] {
        let shown = shownTabs
        return WindowTabs.listed(shown.indices.map { (id: $0, window: shown[$0].windowID) }, in: surface.id, windows: windowIDs).map { shown[$0] }
    }

    /// Every strip's run is worked out again (the tabs changed, a title or a project did).
    func refreshStrips() {
        for surface in surfaces { surface.strip.refresh() }
    }

    /// A strip's tab on screen: a window shows its tab when it is up.
    func showsTabs(on surface: TabSurface) -> Bool {
        surface.shown != nil && surface.window?.isVisible == true
    }

    /// The tab is on screen in a window that is up. The one meaning of "the user can see this tab", whichever window.
    func isShownInVisibleWindow(_ tab: ClaudeTab) -> Bool {
        let surface = surface(of: tab)
        return surface.shown === tab && showsTabs(on: surface)
    }

    /// Every open list under a strip (Panel access refuses while one is up).
    var openStripList: StripList? { surfaces.lazy.compactMap { $0.strip.openList }.first }

    // MARK: Showing a tab in its window

    /// Brings a tab window forward with the keyboard, and the rest of the Space with it if it was hidden (`showSpace`). A window of another Space switches to that Space first
    /// (`switchSpace`): with `activate`, the one place a Space is switched to show something.
    func bringForward(_ surface: TabSurface) {
        guard surface.window != nil else { return }
        if let space = surface.space, space != currentSpaceID { return switchSpace(to: space, keying: surface) }
        showSpace(surface)
    }

    /// The surface a show gives the keyboard: the one asked for, else the window that had it last in the current Space, else its first window, else the stage (a window that is
    /// gone, or in another Space, has none).
    func keyTarget(_ requested: TabSurface?) -> TabSurface {
        if let wanted = requested ?? lastKeyed, !wanted.isStage, wanted.window != nil, isInCurrentSpace(wanted) { return wanted }
        return currentSpaceWindows.first { $0.window != nil } ?? stageSurface
    }

    // MARK: Which window has the keyboard

    /// Marks the surface whose window is the key window, as `AppDelegate.spaceHasKey` reads it (`TabSurface.hasKeyboard`), not by whether Varnick is the active app: these non-activating panels are
    /// key while it is not. A window resigns key when the person clicks another app, which is what draws every window quiet then.
    /// The launcher's overlay having it marks the window beneath, where the keyboard returns.
    func refreshKeyMarks() {
        let key = NSApp.keyWindow
        let under = key is SearchOverlayWindow ? overlaySurface : nil
        for surface in surfaces {
            let window: NSWindow? = surface.window
            let marked = surface === under || (window != nil && window === key)
            if surface.hasKeyboard != marked { surface.hasKeyboard = marked }
        }
    }

    /// Follows the key window and the app's activation, a turn later (at a resign the new key window is not known yet). Called once, at launch.
    func watchKeyWindow() {
        let names = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification]
        for name in names {
            surfaceWatches.append(NotificationCenter.default.publisher(for: name).receive(on: RunLoop.main).sink { [weak self] _ in self?.refreshKeyMarks() })
        }
    }

    // MARK: Between windows

    /// The windows ⌘` cycles: the windows of the current Space in creation order (not by position, so moving one reorders nothing), those up.
    var windowCycle: [TabSurface] {
        currentSpaceWindows.filter { $0.window?.isVisible == true }
    }

    /// ⌘` (`step` 1) and ⌘⇧` (-1): the keyboard goes to the next or previous window, and to the pane that had it there. Nothing while a picker or a card is up anywhere.
    /// A picker, a card or an overlay is up: the keys that move the keyboard between windows do nothing.
    private var windowKeysBlocked: Bool { pendingMove != nil || pendingSplit != nil || askingRestart || askingQuit || overlaySurface != nil }

    func focusWindow(by step: Int) {
        guard !windowKeysBlocked else { return }
        let order = windowCycle
        guard let target = WindowFocus.cycle(from: ObjectIdentifier(keySurface), by: step, in: order.map { ObjectIdentifier($0) }),
              let surface = order.first(where: { ObjectIdentifier($0) == target }) else { return }
        surface.pulseToken += 1
        bringForward(surface)
    }

    /// ⌘⇧H/J/K/L with no pane further that way, or none at all (an empty window, the panel on its search or a full view): the keyboard goes to the nearest window that way, on the pane
    /// at its facing edge nearest the one left (the whole window if it has no pane). The panes' rectangles stand for the window, so the choice is the nearest, not exact. False when none lies that way.
    @discardableResult
    func focusAcrossWindows(_ direction: PaneDirection) -> Bool {
        // Taken and nothing done while a picker or a card is up, as ⌘` does.
        guard !windowKeysBlocked else { return true }
        let source = keySurface
        func frame(_ surface: TabSurface) -> NSRect? { surface.window?.frame }
        let up = windowCycle
        let rects = up.compactMap { surface in frame(surface).map { (id: ObjectIdentifier(surface), frame: WindowRect($0)) } }
        let way: WindowFocus.Direction = switch direction {
        case .left: .left
        case .right: .right
        case .up: .up
        case .down: .down
        }
        guard let found = WindowFocus.window(from: ObjectIdentifier(source), way, among: rects),
              let target = up.first(where: { ObjectIdentifier($0) == found }), let from = frame(source), let to = frame(target) else { return false }
        // The pane left, in the tab on screen; with none on screen the whole window.
        let tab = showsTerminal ? source.shown : nil
        let left = tab?.root.leafRects().first(where: { $0.0 === tab?.focused })?.1
        let along = WindowFocus.along(way, leaving: WindowRect(from), pane: left.map { WindowRect($0) })
        // The window brought forward gives the one focus (a page focused twice may blur and refocus). One with no tab on screen has no pane to give it to.
        if let targetTab = target.shown, showsTabs(on: target) {
            let leaves = targetTab.root.leafRects()
            let landing = targetTab.maximizedPane ?? WindowFocus.pane(entering: way, near: along, in: WindowRect(to),
                panes: leaves.map { (id: ObjectIdentifier($0.0), rect: WindowRect($0.1)) }).flatMap { id in leaves.first { ObjectIdentifier($0.0) == id }?.0 }
            targetTab.select(landing ?? targetTab.focused)
        }
        target.pulseToken += 1
        bringForward(target)
        return true
    }

    // MARK: New tabs

    /// ⌘N or the strip's + : the launcher as an overlay over the window it was asked in, so no tabs are hidden, and what is started there opens in that window. With no window it is
    /// the launcher over the main display (the stage), and what is started there makes a window on it.
    func askForNewTab(in surface: TabSurface?) {
        openSearchOverlay(over: surface ?? overlayAnchor)
    }

    // MARK: New windows

    /// ⌘⇧N: a new tab window on the display `TabWindowPlacement.displayForNewWindow` names, and the launcher over it, always as the overlay (not `askForNewTab`'s rule),
    /// so what is started lands there. It is not saved and closes with the launcher until a tab is put in it (`settleNewWindow`).
    func newWindow() {
        // The Restart and Quit cards are answered first, as ⌘` waits for them.
        // With no window to put it by, the launcher over the main display is what ⌘N brings up too: starting a tab there makes the window.
        if currentSpaceWindows.isEmpty { return openSearchOverlay(over: stageSurface) }
        guard !askingRestart, !askingQuit, let display = TabWindowPlacement.displayForNewWindow(avoiding: displayID(of: keySurface), among: Self.currentDisplays()) else {
            return NSSound.beep()
        }
        let from = keySurface
        from.strip.closeList()
        pendingSplit = nil
        pendingMove = nil
        let surface = openWindow(on: display)
        surface.isNew = true
        surface.cameFrom = from
        openSearchOverlay(over: surface)
    }

    /// The id of the display `surface`'s window is on.
    func displayID(of surface: TabSurface) -> String? {
        surface.window?.screen.flatMap { Self.display(of: $0)?.id }
    }

    /// A window ⌘⇧N made, once the launcher over it is gone: with a tab in it, an ordinary window from now on (`isNew` ends); with none, closed. `keying` is where the keyboard goes
    /// if it had it, else the window ⌘⇧N was pressed in. Returns whether it closed.
    @discardableResult
    func settleNewWindow(_ surface: TabSurface, keying: TabSurface? = nil) -> Bool {
        guard surface.isNew, overlaySurface !== surface, windowSurfaces.contains(where: { $0 === surface }) else { return false }
        guard WindowTabs.isPendingNew(made: true, tabs: tabs(in: surface).count) else {
            surface.isNew = false
            return false
        }
        closeWindow(surface, handingKeyboardTo: keying ?? cameBack(from: surface))
        return true
    }

    /// The window ⌘⇧N was pressed in while it is still there, else the stage.
    func cameBack(from surface: TabSurface) -> TabSurface {
        guard let back = surface.cameFrom, back !== surface, back.isStage || windowSurfaces.contains(where: { $0 === back }) else { return stageSurface }
        return back
    }

    // MARK: Moving a tab

    /// The picker over the key window's tab (Move tab to a window).
    func askMove() {
        guard showsTerminal, let tab = activeTab else { return }
        let from = surface(of: tab)
        from.strip.closeList()
        pendingSplit = nil
        let displays = Self.currentDisplays()
        let here = displayID(of: from)
        // A new window is preselected on a display other than the one the tab is on, when there is one (`TabWindowPlacement.displayForNewWindow`, which ⌘⇧N uses too).
        let preferred = TabWindowPlacement.displayForNewWindow(avoiding: here, among: displays)?.id
        var targets: [MoveRow] = []
        for display in displays {
            targets.append(MoveRow(target: .newWindow(display), title: "New window on \(display.name)", detail: display.id == here ? "this display" : ""))
        }
        func showing(_ surface: TabSurface) -> String { surface.shown.map { "showing " + ($0.name ?? $0.focused.label) } ?? "empty" }
        for other in currentSpaceWindows where other !== from {
            let screen = other.window?.screen?.localizedName ?? "a display"
            targets.append(MoveRow(target: .window(other), title: "Window on \(screen)", detail: showing(other)))
        }
        // The other Spaces' windows, by the display each is meant for (a window that is ordered out may report no screen); choosing one follows the tab there (`activate`).
        for other in windowSurfaces where other.space != currentSpaceID {
            let screen = other.wanted.displayName ?? "a display"
            targets.append(MoveRow(target: .window(other), title: "Space \(spaceName(of: other)) · Window on \(screen)", detail: showing(other)))
        }
        moveSelection = targets.firstIndex { row in
            if case .newWindow(let display) = row.target { return display.id == preferred }
            return false
        } ?? 0
        pickerSurface = from
        pendingMove = MovePicker(tab: tab, targets: targets)
    }

    /// The picker over the key window's focused pane (Move pane): every other tab of the machine the pane runs on, a new tab in each window and a new window on each display, as `PaneMove.rows`
    /// lists them. A pane that can't be moved says why on itself and opens nothing.
    func askMovePane() {
        guard showsTerminal, let tab = activeTab else { return }
        let moved = tab.focused
        let from = surface(of: tab)
        from.strip.closeList()
        pendingSplit = nil
        let source = moveFacts(of: tab)
        if let reason = moveRefusal(of: moved, from: tab, into: nil) { return moved.showRefusal(reason) }
        // Within the current Space: the tabs of other Spaces' windows and those windows are left out.
        let inSpace = shownTabs.filter { isInCurrentSpace(surface(of: $0)) }
        let byID = Dictionary(inSpace.map { (ObjectIdentifier($0), $0) }, uniquingKeysWith: { first, _ in first })
        let displays = Self.currentDisplays()
        let here = displayID(of: from)
        func screen(of surface: TabSurface) -> String { surface.window?.screen?.localizedName ?? "a display" }
        let rows = PaneMove.rows(moving: source.id, tabs: inSpace.map { moveFacts(of: $0) }, windows: currentSpaceWindows.map(\.id), keyWindow: from.id, displays: displays.map(\.id))
        let targets = rows.compactMap { row -> MoveRow? in
            switch row.target {
            case .tab(let id):
                guard let other = byID[id] else { return nil }
                let home = surface(of: other), count = other.sessions.count
                return MoveRow(target: .tab(other), title: other.name ?? other.focused.label,
                               detail: "Window on \(screen(of: home)) · \(count) pane\(count == 1 ? "" : "s")", refusal: row.refusal)
            case .newTab(let window):
                guard let home = windowSurfaces.first(where: { $0.id == window }) else { return nil }
                return MoveRow(target: .newTab(home), title: "New tab in the window on \(screen(of: home))",
                               detail: home.shown.map { "showing " + ($0.name ?? $0.focused.label) } ?? "empty")
            case .newWindow(let id):
                guard let display = displays.first(where: { $0.id == id }) else { return nil }
                return MoveRow(target: .newWindow(display), title: "New window on \(display.name)", detail: display.id == here ? "this display" : "")
            }
        }
        // The first tab that can take the pane is preselected.
        moveSelection = targets.firstIndex { $0.refusal == nil } ?? 0
        pickerSurface = from
        pendingMove = MovePicker(tab: tab, subject: .pane(moved), targets: targets)
    }

    /// Keys while the move picker is up: ↑ and ↓ move, ↩ picks, esc cancels, 1 to 9 pick that row. For a pane ↩ puts it beside the target tab's focused pane and ⇧↩ below it.
    func moveKey(_ event: NSEvent) {
        guard let picker = pendingMove else { return }
        switch Int(event.keyCode) {
        case kVK_Escape: finishMove(nil)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard picker.targets.indices.contains(moveSelection) else { return NSSound.beep() }
            finishMove(picker.targets[moveSelection], below: event.modifierFlags.contains(.shift))
        case kVK_UpArrow: moveSelection = max(moveSelection - 1, 0)
        case kVK_DownArrow: moveSelection = max(min(moveSelection + 1, picker.targets.count - 1), 0)
        default:
            let typed = event.modifierFlags.isDisjoint(with: [.command, .control]) ? event.charactersIgnoringModifiers ?? "" : ""
            if let digit = Int(typed), (1...9).contains(digit), picker.targets.indices.contains(digit - 1) {
                finishMove(picker.targets[digit - 1])
            } else {
                NSSound.beep()
            }
        }
    }

    /// Moves what the picker was opened on (the tab, or its focused pane) to the row, or closes the picker (nil). A row another machine controls is listed with its reason and
    /// does nothing but beep: the picker stays up for another choice.
    func finishMove(_ row: MoveRow?, below: Bool = false) {
        guard let picker = pendingMove else { return }
        if row?.refusal != nil { return NSSound.beep() }
        pendingMove = nil
        pickerSurface = nil
        // The tab may have gone while the picker was up (a move another machine made emptied it): nothing is shown or moved for a tab that is no longer one.
        guard tabs.contains(where: { $0 === picker.tab }) else { return }
        guard let target = row?.target else { return picker.tab.focus(picker.tab.focused) }
        if let pane = picker.pane { return movePane(pane, from: picker.tab, to: target, below: below) }
        switch target {
        case .window(let surface): move(picker.tab, to: surface)
        case .newWindow(let display): move(picker.tab, to: openWindow(on: display))
        case .tab, .newTab, .place, .newTabAt, .newWindowAt: break
        }
    }

    /// Puts the whole tab in `target`, shows it there with the keyboard in its focused pane, and gives the surface it left a tab to show (the next in its strip,
    /// else none: a window stays open and empty). Nothing ends: the panes' views move with the tab (where-it-breaks, Windows). `showing` off (a card dropped on the session board's list) only
    /// puts the tab on screen in its new window: the overlay stays up, no Space is switched, no window comes forward and the keyboard stays where it was.
    func move(_ tab: ClaudeTab, to target: TabSurface, showing: Bool = true) {
        guard tabs.contains(where: { $0 === tab }) else { return }
        let from = surface(of: tab)
        guard from !== target else { return activate(tab) }
        pendingSplit = nil
        from.strip.closeList()
        target.strip.closeList()
        if renamingTab === tab { renamingTab = nil }
        // The neighbour in the strip it leaves, worked out before the tab goes (`WindowTabs.shown`).
        let listing = from.strip.tabs
        let index = listing.firstIndex { $0 === tab }
        let next = index.flatMap { WindowTabs.shown(afterRemoving: $0, from: listing) }
        tab.windowID = target.id
        // A window ⌘⇧N made and not yet filled is an ordinary window with a tab in it.
        target.isNew = false
        if from.shown === tab {
            // The neighbour is shown the one way (`activate`), without bringing its window forward: the moved tab takes the keyboard below. None is the empty window.
            if let next { activate(next, keepingBoard: true, bringing: false) } else { from.shown = nil }
        }
        refreshStrips()
        saveSessions()
        if showing { activate(tab) } else { activate(tab, keepingBoard: true, bringing: false, keepingPickers: true) }
    }

    // MARK: Windows

    /// The displays as AppKit lists them, for `TabWindowPlacement`.
    static func currentDisplays() -> [TabWindowPlacement.Display] {
        NSScreen.screens.enumerated().compactMap { index, screen in
            display(of: screen, isMain: index == 0)
        }
    }

    static func display(of screen: NSScreen) -> TabWindowPlacement.Display? {
        display(of: screen, isMain: screen == NSScreen.screens.first)
    }

    private static func display(of screen: NSScreen, isMain: Bool) -> TabWindowPlacement.Display? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) as String? else { return nil }
        return TabWindowPlacement.Display(id: text, name: screen.localizedName, visible: WindowRect(screen.visibleFrame), isMain: isMain)
    }

    /// A surface for a window, with its strip and the model watching it. No window yet.
    func makeSurface(id: UUID, wanted: TabWindowPlacement.Wanted, space: UUID) -> TabSurface {
        let surface = TabSurface(id: id)
        surface.wanted = wanted
        surface.space = space
        watch(surface)
        return surface
    }

    func watch(_ surface: TabSurface) {
        surface.strip.model = self
        surfaceWatches.append(surface.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() })
    }

    /// A new tab window filling `display`, shown.
    @discardableResult
    func openWindow(on display: TabWindowPlacement.Display, in space: UUID? = nil, quietly: Bool = false) -> TabSurface {
        openWindow(wanted: .filling(display, among: Self.currentDisplays()), in: space, quietly: quietly)
    }

    /// A new tab window where `wanted` says, shown, in `space` (the current Space when none is given). A window of another Space is not shown: that Space's switch brings it up.
    @discardableResult
    func openWindow(wanted: TabWindowPlacement.Wanted, in space: UUID? = nil, quietly: Bool = false) -> TabSurface {
        let surface = makeSurface(id: UUID(), wanted: wanted, space: space ?? currentSpaceID)
        windowSurfaces.append(surface)
        makeWindow(for: surface, placing: true, quietly: quietly)
        return surface
    }

    /// Launch: a window for every one that was saved, each on its display or waiting on the main one, in the order they were saved.
    func openRestoredWindows() {
        for surface in windowSurfaces where surface.window == nil { makeWindow(for: surface, placing: false) }
        replaceWindows()
        displayChangeModel = self
        CGDisplayRegisterReconfigurationCallback(displayReconfigured, nil)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.displaysAreChanging()
                self?.replaceWindows()
            }
        }
    }

    private func makeWindow(for surface: TabSurface, placing: Bool, quietly: Bool = false) {
        let host = NSHostingView(rootView: TabWindowView(model: self, surface: surface))
        host.sizingOptions = []
        // Round the real window surface so corners and shadow match the SwiftUI shape, as the panel's do.
        host.wantsLayer = true
        host.layer?.cornerRadius = Theme.corner
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        let window = TabWindow(contentView: host)
        window.surface = surface
        window.delegate = windowDelegate
        surface.window = window
        if placing { placeWindow(surface, stepped: windowSurfaces.filter { $0 !== surface && $0.displaced }.count) }
        // A window made by the user comes up with the Space they are in; a restored one is shown by the launch's show. One made while Varnick is hidden (a tab nobody aimed, with no
        // window to land in) waits for the next show. `quietly` is a window made for a tab the person did not ask for (a paired Mac's, a session's): it is ordered in only while
        // Varnick is the active app, or it would come up over the app the person is working in, though the Space is up.
        if placing, VarnickShown.isUp, surface.space == currentSpaceID, !quietly || NSApp.isActive { window.orderFront(nil) }
    }

    /// The frame the surface's wish comes to now (`TabWindowPlacement.place`), set without taking it for the user's move.
    private func placeWindow(_ surface: TabSurface, stepped: Int) {
        guard let window = surface.window, let placement = TabWindowPlacement.place(surface.wanted, among: Self.currentDisplays(), stepped: stepped) else { return }
        placingWindows = true
        defer { placingWindows = false }
        surface.displaced = !placement.onHome
        window.setFrame(CGRect(placement.frame), display: true)
    }

    /// The displays changed (one was unplugged or plugged in, or they were arranged again): each window goes where its wish comes to now. One whose display
    /// is gone waits on the main display, stepped down from the others there, and goes back when its display returns (`TabWindowPlacement`).
    func replaceWindows() {
        let displays = Self.currentDisplays()
        var stepped = 0
        placingWindows = true
        defer { placingWindows = false }
        for surface in windowSurfaces {
            guard let window = surface.window, let placement = TabWindowPlacement.place(surface.wanted, among: displays, stepped: stepped) else { continue }
            surface.displaced = !placement.onHome
            if !placement.onHome { stepped += 1 }
            let frame = CGRect(placement.frame)
            if window.frame != frame { window.setFrame(frame, display: true) }
        }
    }

    /// The displays are being reconfigured, or just were: for a moment, a move or a resize is AppKit's, made as a display goes or comes, and must not become a window's
    /// wish. Started by the system's reconfiguration callback (each call, the completion included) and by `didChangeScreenParameters`, and kept until 1.5 s after
    /// the last of them.
    func displaysAreChanging() {
        displaysChanging = true
        displaysChangingEnd?.cancel()
        displaysChangingEnd = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.displaysChanging = false
        }
    }

    /// A window moved or was resized. Unless the displays are changing, that is the user (a drag, a resize, a window manager), and it is where the window wants to
    /// be from now on, on whichever display it is on. While its own display is gone it waits on the main one, and a move AppKit makes then must not become its wish.
    func frameChanged(of surface: TabSurface) {
        guard !placingWindows, !displaysChanging, let window = surface.window else { return }
        guard let wanted = TabWindowPlacement.wanted(for: WindowRect(window.frame), among: Self.currentDisplays()) else { return }
        surface.wanted = wanted
        surface.displaced = false
        saveWindowsSoon()
    }

    /// A drag reports many moves: one save a moment after the last.
    private func saveWindowsSoon() {
        windowSave?.cancel()
        windowSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled, let self else { return }
            self.saveSessions()
        }
    }

    /// Closing a window (its button, or the Close window shortcut) ends nothing: its tabs go to the previous window of its Space in ⌘` order (the next if it was the first), and the first
    /// of them comes up there (`Spaces.heir`). The Space's last window closes only when it holds no tab, and a line says why when it does not. Closing it deletes the Space and Varnick lands on
    /// the one before it (`removeEmptySpace`), unless it is the only Space: that one stays and Varnick is left hidden, since there is nothing to show. The keyboard follows if the closed
    /// window had it.
    func closeWindow(_ surface: TabSurface, handingKeyboardTo heir: TabSurface? = nil) {
        guard let windowID = surface.id, windowSurfaces.contains(where: { $0 === surface }) else { return }
        let order = windows(in: surface.space).compactMap(\.id)
        if let why = Stage.closeRefusal(order: order, closing: windowID, holdsTabs: !tabs(in: surface).isEmpty) {
            NSSound.beep()
            return say(why, on: surface)
        }
        // The launcher's overlay over this window goes with it.
        if overlaySurface === surface { closeSearchOverlay() }
        // A picker over this window goes with it; the move picker also lists windows as targets, so it goes whichever window it was asked in.
        if pickerSurface === surface { pendingSplit = nil }
        pendingMove = nil
        let moving = tabs.filter { $0.windowID == surface.id }
        let hadKey = surface.window?.isKeyWindow == true
        let inCurrent = surface.space == currentSpaceID
        // Nil when it was the Space's last window, which held no tab: a run nobody opened, still in it, has no window until it is shown (`home(_:)`).
        let landing: TabSurface? = switch Spaces.heir(closing: windowID, order: order, holdsTabs: false, panelExists: false) {
        case .window(let id): windowSurfaces.first { $0.id == id }
        default: nil
        }
        for tab in moving { tab.windowID = landing?.id }
        windowSurfaces.removeAll { $0 === surface }
        surface.window?.orderOut(nil)
        surface.window?.contentView = nil
        surface.window?.close()
        surface.window = nil
        refreshStrips()
        saveSessions()
        for (space, keyed) in keyedInSpace where keyed === surface { keyedInSpace[space] = nil }
        // The Space's last window: the Space goes with it (unless it is the only one), and the switch has already shown the Space it fell back to, so there is nothing left to show or hide.
        if removeEmptySpace(leftBy: surface.space) { return }
        let first = moving.first { !$0.isHiddenRun }
        if let first { activate(first) }
        // Nothing left in the Space to show: Varnick hides, as closing the launcher over the stage does.
        if inCurrent, Stage.hidesWhenClosed(windowsInSpace: currentSpaceWindows.count) {
            if VarnickShown.isUp { onDismiss() }
            return
        }
        // A window that had the keyboard hands it on, even with no tab to move: ordering it out would leave no Space window key.
        if first != nil || hadKey { showSpace(first == nil ? heir ?? landing ?? stageSurface : landing ?? stageSurface) }
    }

    /// The key that closes the key window, when a tab window is key.
    func closeKeyWindow() -> Bool {
        let surface = keySurface
        guard !surface.isStage else { return false }
        closeWindow(surface)
        return true
    }

    // MARK: Saved windows

    var savedWindows: [SessionStore.SavedWindow]? {
        // A window ⌘⇧N made and nothing yet put in is never saved (`WindowTabs.isPendingNew`).
        let kept = windowSurfaces.filter { !WindowTabs.isPendingNew(made: $0.isNew, tabs: tabs(in: $0).count) }
        return kept.isEmpty ? nil : kept.compactMap { surface in
            surface.id.map { SessionStore.SavedWindow(id: $0, wanted: surface.wanted, shown: surface.shown?.id, space: surface.space) }
        }
    }

    /// Makes the Spaces and the surfaces of the saved windows, before the tabs are made, so each tab finds its window (`WindowTabs.owner`). What is missing or unknown comes to the
    /// fallbacks of `Spaces.resolve`: nothing is hidden by surprise. The window last keyed in each Space is not saved: each Space's keyboard starts on its first window.
    func restoreWindows(_ saved: [SessionStore.SavedWindow], spaces savedSpaces: [Space]?, current: UUID?) {
        // A saved Space with no window goes, as one does when its last window closes (never the last; the current one falls to the first, as an unknown one does). Before any window is made,
        // so none is taken for missing; the stray tabs `homeSavedStrays` homes later land in the Space that is current by then.
        let resolved = Spaces.prunedAtLaunch(Spaces.resolve(spaces: savedSpaces, current: current, windows: saved.map { (id: $0.id, space: $0.space) }))
        spaces = resolved.spaces
        currentSpaceID = resolved.current
        windowSurfaces = saved.map { makeSurface(id: $0.id, wanted: $0.wanted, space: resolved.windowSpace[$0.id] ?? resolved.current) }
    }

    /// After the tabs are made: each window shows the tab it showed, else its first.
    func restoreShownTabs(_ saved: [SessionStore.SavedWindow]) {
        for window in saved {
            guard let surface = windowSurfaces.first(where: { $0.id == window.id }) else { continue }
            let own = tabs(in: surface)
            surface.shown = own.first { $0.id == window.shown } ?? own.first
        }
        // The window `homeSavedStrays` made is not in the saved list.
        for surface in windowSurfaces where surface.shown == nil { surface.shown = tabs(in: surface).first }
    }

    // MARK: No panel (slice (d) of option 06)

    /// The one place an older file's panel is retired: tabs it left in no window (an older build's panel held them; so does a window the file names that is not in its list) go
    /// together into one new window of the current Space, at the frame the panel had (`TabSurface.wanted`), and the next save writes the window. A run nobody has opened has no
    /// window (`home(_:)`). Nothing is dropped and nothing is doubled (`Stage.strays`). Called once the tabs are made, before `restoreShownTabs`.
    func homeSavedStrays() {
        let visible = shownTabs
        let strays = Set(Stage.strays(tabs: visible.map { (id: $0.id, window: $0.windowID) }, windows: windowIDs))
        guard !strays.isEmpty else { return }
        let space = currentSpace
        let id = UUID()
        let displays = Self.currentDisplays()
        let wanted = Self.oldPanelFrame().flatMap { TabWindowPlacement.wanted(for: WindowRect($0), among: displays) }
            ?? displays.first(where: \.isMain).map { TabWindowPlacement.Wanted.filling($0, among: displays) }
            ?? TabWindowPlacement.Wanted(displayID: nil, displayName: nil)
        windowSurfaces.append(makeSurface(id: id, wanted: wanted, space: space.id))
        for tab in visible where strays.contains(tab.id) { tab.windowID = id }
    }

    /// Where the panel's tab view was last put (`terminalFrame`), else where it would have hung from the search's remembered spot, if either is on a display now. The keys stay in
    /// place for an older build (nothing writes them any more).
    private static func oldPanelFrame() -> CGRect? {
        let defaults = UserDefaults.standard
        let screens = NSScreen.screens
        if let saved = defaults.string(forKey: "terminalFrame").map(NSRectFromString), screens.contains(where: { $0.visibleFrame.intersects(saved) }) { return saved }
        guard let top = defaults.string(forKey: "panelTopLeft").map(NSPointFromString), screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(top) }) else { return nil }
        let height = LauncherModel.claudeHeaderHeight + 1 + LauncherModel.claudeTerminalHeight
        return CGRect(x: top.x, y: top.y - height, width: LauncherModel.panelWidth, height: height)
    }

    /// The window a tab nobody aimed lands in (`Stage.landing`): the one aimed at (the window the launcher was brought up from, or the opener's, which may be in another Space, where
    /// the tab waits), else the current Space's key window, else its first, else a new one on the main display. A tab made for a run nobody has opened takes none until it is shown.
    func landingWindow(wanted: TabSurface?, quietly: Bool = false) -> TabSurface {
        let all = windowSurfaces.compactMap(\.id)
        let key = keySurface.id.flatMap { id in currentSpaceWindows.contains { $0.id == id } ? id : nil }
        let pending = Set(currentSpaceWindows.filter { WindowTabs.isPendingNew(made: $0.isNew, tabs: tabs(in: $0).count) }.compactMap(\.id))
        switch Stage.landing(wanted: wanted?.id, all: all, key: key, inSpace: currentSpaceWindows.compactMap(\.id), pending: pending) {
        case .window(let id): return windowSurfaces.first { $0.id == id } ?? stageSurface
        case .newWindow:
            let displays = Self.currentDisplays()
            guard let main = displays.first(where: \.isMain) ?? displays.first else {
                // No display to fill (none is listed): a window with no wish, which `replaceWindows` places when one comes.
                return openWindow(wanted: TabWindowPlacement.Wanted(displayID: nil, displayName: nil), quietly: quietly)
            }
            return openWindow(on: main, quietly: quietly)
        }
    }

    /// A tab the person did not ask for and that is not shown (a paired Mac's start, open, resume or reopen here): in a window by the landing rule, appended, and shown in that window
    /// only if the window had no tab on screen. Brings nothing forward and takes no activation (`quietly`). The one place such a tab gets its window: every path that makes a tab
    /// but `addTab` and the user's own reopen goes through here, so no tab but an unopened run (`ClaudeTab.isHiddenRun`) is ever in no window.
    func appendUnaimed(_ tab: ClaudeTab) {
        tab.windowID = tab.isHiddenRun ? nil : landingWindow(wanted: nil, quietly: true).id
        tabs.append(tab)
        showIfAlone(tab)
    }

    /// A window with nothing on screen shows the tab that landed in it.
    func showIfAlone(_ tab: ClaudeTab) {
        let surface = surface(of: tab)
        if !surface.isStage, surface.shown == nil { surface.shown = tab }
    }

    /// The window `tab` is in, given one when it has none (a run nobody had opened, now shown): by the landing rule.
    @discardableResult
    func home(_ tab: ClaudeTab) -> TabSurface {
        let current = surface(of: tab)
        guard current.isStage else { return current }
        let landing = landingWindow(wanted: searchTarget)
        tab.windowID = landing.id
        refreshStrips()
        return landing
    }

    /// A line a window says under its tab for a few seconds.
    func say(_ text: String, on surface: TabSurface) {
        surface.note = text
        Task { [weak surface] in
            try? await Task.sleep(for: .seconds(5))
            if let surface, surface.note == text { surface.note = nil }
        }
    }

    /// After `tabs` changed: a window whose tab is gone shows the tab that took its place in its strip, else none. `old` is the list before.
    func reconcileWindows(from old: [ClaudeTab]) {
        for surface in windowSurfaces {
            // A tab added to an empty window (a session's `tab_open`) is its first, and shows.
            if surface.shown == nil, let first = tabs(in: surface).first {
                surface.shown = first
                surface.isNew = false
                continue
            }
            guard let shown = surface.shown, !tabs.contains(where: { $0 === shown }) || shown.windowID != surface.id else { continue }
            let before = old.filter { $0.windowID == surface.id && !$0.isHiddenRun }
            let index = before.firstIndex { $0 === shown } ?? before.count
            let rest = tabs(in: surface)
            surface.shown = rest.isEmpty ? nil : rest[min(index, rest.count - 1)]
            if let next = surface.shown, surface.window?.isKeyWindow == true { next.focus(next.focused) }
        }
        // A picker over a tab that was the window's last has nothing to act on, and would take the empty window's keys.
        if let picker = pickerSurface, !picker.isStage, picker.shown == nil {
            pendingSplit = nil
            pendingMove = nil
        }
    }
}

/// The model the system's display callback tells (`LauncherModel.openRestoredWindows` sets it, once). A C callback has no context to capture, so it is held here.
private nonisolated(unsafe) weak var displayChangeModel: LauncherModel?

/// Called by the system before a display configuration changes, once for each display that changes, and again when it is done. Every call, the completion included,
/// starts the quiet period over, so the windows AppKit moves in between and just after are not taken for the user's (`LauncherModel.displaysAreChanging`).
private func displayReconfigured(_ display: CGDirectDisplayID, _ flags: CGDisplayChangeSummaryFlags, _ info: UnsafeMutableRawPointer?) {
    if Thread.isMainThread {
        MainActor.assumeIsolated { displayChangeModel?.displaysAreChanging() }
    } else {
        DispatchQueue.main.async { displayChangeModel?.displaysAreChanging() }
    }
}

extension WindowRect {
    init(_ rect: CGRect) { self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height) }
}

extension CGRect {
    init(_ rect: WindowRect) { self.init(x: rect.x, y: rect.y, width: rect.width, height: rect.height) }
}
