import AppKit
import VarnickPeer
import SwiftUI

enum SplitAxis: String, Codable {
    case sideBySide   // ⌘⇧E: divider runs top to bottom
    case stacked      // ⌘⇧O: divider runs left to right
}

enum PaneDirection { case left, down, up, right }

enum PaneKind: Equatable {
    case claude, terminal, web
    case app(CustomApp)
    /// A custom app of the host of another machine's tab, listed by `apps`: it runs there (ADR 0035).
    case hostApp(PeerApp)

    static let builtIns: [PaneKind] = [.claude, .terminal, .web]

    var title: String {
        switch self {
        case .claude: "Claude"
        case .terminal: "Terminal"
        case .web: "Browser"
        case .app(let app): app.name
        case .hostApp(let app): app.name
        }
    }
    /// Picker shortcut of a built-in; an app's is assigned when the picker opens (`PickerItem`).
    var key: String? {
        switch self {
        case .claude: "c"
        case .terminal: "t"
        case .web: "b"
        case .app, .hostApp: nil
        }
    }
    var source: String {
        switch self {
        case .claude: "claude"
        case .terminal: "terminal"
        case .web: "web"
        case .app, .hostApp: "app"
        }
    }
    /// SF Symbol in place of the source's own.
    var symbol: String? {
        switch self {
        case .app(let app): app.symbol
        case .hostApp(let app): CustomApp.symbol(for: app.icon)
        default: nil
        }
    }
}

/// A tile in the split picker and the key that picks it (nil: reached by arrows only).
struct PickerItem: Equatable {
    let kind: PaneKind
    let key: String?

    /// Tiles per row; a longer list wraps.
    static let perRow = 4

    /// Where an arrow key takes the selection. Left and right step through the list; up and down
    /// move a row, wrapping to the same column at the other end (a single row steps instead).
    static func move(from i: Int, count: Int, _ direction: PaneDirection) -> Int {
        guard count > 0 else { return 0 }
        if (direction == .up || direction == .down) && count > perRow {
            let column = i % perRow
            if direction == .down { return i + perRow < count ? i + perRow : column }
            return i >= perRow ? i - perRow : (count - 1 - column) / perRow * perRow + column
        }
        return direction == .left || direction == .up ? (i + count - 1) % count : (i + 1) % count
    }

    /// The built-ins, then the apps, each with its key.
    static func items(apps: [CustomApp]) -> [PickerItem] {
        let keys = CustomApp.assignKeys(taken: PaneKind.builtIns.compactMap(\.key), to: apps)
        return PaneKind.builtIns.map { PickerItem(kind: $0, key: $0.key) }
            + zip(apps, keys).map { PickerItem(kind: .app($0), key: $1) }
    }
}

extension PickerItem {
    /// The built-ins, then the apps another machine's tab can run, each with the key that machine gave it unless a built-in has it.
    static func items(hostApps: [PeerApp]) -> [PickerItem] {
        let taken = Set(PaneKind.builtIns.compactMap(\.key))
        return items(apps: []) + hostApps.map { app in
            PickerItem(kind: .hostApp(app), key: app.key.flatMap { $0.count == 1 && !taken.contains($0.lowercased()) ? $0.lowercased() : nil })
        }
    }
}

/// Card over the panes asking what a ⌘⇧E / ⌘⇧O split should hold. Keys go through the
/// app's key monitor (LauncherModel.pickerKey), so the terminal never sees them.
struct SplitPicker: View {
    @ObservedObject var model: LauncherModel
    let axis: SplitAxis

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: axis == .sideBySide ? "rectangle.split.2x1" : "rectangle.split.1x2")
                    .foregroundStyle(.secondary)
                Text(axis == .sideBySide ? "Split side by side with…" : "Split top and bottom with…")
                    .font(.system(size: 13, weight: .semibold))
            }
            if model.pickerAsksAddress {
                addressField
            } else {
                grid
            }
            HStack(spacing: 12) {
                KeyHint(label: model.pickerAsksAddress ? "Open" : "Pick", keys: ["↩"])
                KeyHint(label: model.pickerAsksAddress ? "Back" : "Cancel", keys: ["esc"])
            }
            .font(.system(size: 11))
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
    }

    @FocusState private var addressFocused: Bool

    /// The address of a page in a tab of another machine, typed here: it opens there, where it is loaded from.
    private var addressField: some View {
        TextField("localhost:3000 or a URL, opened on the host", text: $model.pickerAddress)
            .textFieldStyle(.roundedBorder)
            .focused($addressFocused)
            .onAppear { DispatchQueue.main.async { addressFocused = true } }
            .onSubmit { model.finishSplit(.web, address: model.pickerAddress) }
            .onKeyPress(.escape) { model.cancelAddress(); return .handled }
            .frame(width: 360)
    }

    private static let tileWidth: CGFloat = 92, tileHeight: CGFloat = 96, tileSpacing: CGFloat = 8
    /// Rows shown at once; more scroll, following the selection.
    private static let visibleRows = 3

    /// Tiles in rows of `PickerItem.perRow`; the card is at most four tiles wide (424 with its
    /// padding), inside the panel's 480 minimum.
    private var grid: some View {
        let count = model.pickerItems.count
        let rows = (count + PickerItem.perRow - 1) / PickerItem.perRow
        let shown = CGFloat(min(rows, Self.visibleRows))
        return ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: rows > Self.visibleRows) {
                VStack(spacing: Self.tileSpacing) {
                    ForEach(0..<rows, id: \.self) { row in
                        HStack(spacing: Self.tileSpacing) {
                            ForEach(row * PickerItem.perRow..<min((row + 1) * PickerItem.perRow, count), id: \.self) { i in
                                tile(model.pickerItems[i], selected: i == model.pickerSelection).id(i)
                            }
                        }
                    }
                }
            }
            .frame(width: CGFloat(min(count, PickerItem.perRow)) * (Self.tileWidth + Self.tileSpacing) - Self.tileSpacing,
                   height: shown * Self.tileHeight + (shown - 1) * Self.tileSpacing)
            .onChange(of: model.pickerSelection) { _, now in proxy.scrollTo(now) }
        }
    }

    private func tile(_ item: PickerItem, selected: Bool) -> some View {
        Button { model.finishSplit(item.kind) } label: {
            VStack(spacing: 6) {
                SourceTile(source: item.kind.source, size: 30, symbol: item.kind.symbol)
                Text(item.kind.title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .padding(.horizontal, 4)
                // Blank for an app with no key, so the tiles stay level.
                Text((item.key ?? " ").uppercased())
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(minWidth: 18, minHeight: 18)
                    .background(item.key == nil ? .clear : Theme.tileFill,
                                in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .foregroundStyle(.secondary)
            }
            .frame(width: Self.tileWidth, height: Self.tileHeight)
            .background(selected ? Theme.selection : .clear,
                        in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(selected ? Color.accentColor.opacity(0.6) : Theme.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A tab's panes, saved so splits come back after a relaunch.
indirect enum PaneLayout: Codable, Equatable {
    case leaf(SessionRecord)
    case split(axis: SplitAxis, fraction: Double, first: PaneLayout, second: PaneLayout)

    var records: [SessionRecord] {
        switch self {
        case .leaf(let r): [r]
        case .split(_, _, let a, let b): a.records + b.records
        }
    }

    /// The records side by side, equal in width: how a tab of another machine's sessions is laid out here.
    static func sideBySide(_ records: [SessionRecord]) -> PaneLayout {
        guard let first = records.first else { preconditionFailure("A layout holds a record") }
        guard records.count > 1 else { return .leaf(first) }
        return .split(axis: .sideBySide, fraction: 1 / Double(records.count), first: .leaf(first), second: sideBySide(Array(records.dropFirst())))
    }

    /// Every record changed by `change`.
    func mapping(_ change: (inout SessionRecord) -> Void) -> PaneLayout {
        switch self {
        case .leaf(var r):
            change(&r)
            return .leaf(r)
        case .split(let axis, let fraction, let a, let b):
            return .split(axis: axis, fraction: fraction, first: a.mapping(change), second: b.mapping(change))
        }
    }

    /// The layout with every opened-by mark that names a pane outside it dropped: only `tab_open` puts such a mark on a pane, and a tab reopened is no
    /// longer the opener's to end (option 06 of `sessions-cant-start-sessions-in-other-projects`). A `pane_open` mark names a pane of the tab, and stays.
    func droppingForeignMarks() -> PaneLayout {
        let ids = Set(records.map(\.id))
        return mapping { if let mark = $0.openedBy, !ids.contains(mark) { $0.openedBy = nil } }
    }

    /// The record with `record`'s id replaced by it, as a pane leaves the layout of a tab being closed.
    func replacing(_ record: SessionRecord) -> PaneLayout {
        mapping { if $0.id == record.id { $0 = record } }
    }

    /// Drops leaves `keep` rejects; a split left with one side collapses into it.
    func pruned(_ keep: (SessionRecord) -> Bool) -> PaneLayout? {
        switch self {
        case .leaf(let r):
            return keep(r) ? self : nil
        case .split(let axis, let fraction, let a, let b):
            switch (a.pruned(keep), b.pruned(keep)) {
            case let (a?, b?): return .split(axis: axis, fraction: fraction, first: a, second: b)
            case let (a?, nil): return a
            case let (nil, b?): return b
            case (nil, nil): return nil
            }
        }
    }
}

/// Binary split tree. A node is a leaf (one session) or a split with exactly two
/// children. Nodes change in place, so parent links and the tab's root stay valid.
@MainActor
final class PaneNode: ObservableObject, Identifiable {
    let id = UUID()
    @Published private(set) var session: ClaudeSession?
    @Published private(set) var axis: SplitAxis = .sideBySide
    @Published private(set) var children: [PaneNode] = []
    /// First child's share of the space.
    @Published var fraction: CGFloat = 0.5
    weak var parent: PaneNode?

    init(session: ClaudeSession) {
        self.session = session
    }

    init(axis: SplitAxis, fraction: CGFloat, first: PaneNode, second: PaneNode) {
        self.axis = axis
        self.fraction = fraction
        children = [first, second]
        first.parent = self
        second.parent = self
    }

    var leaves: [ClaudeSession] {
        if let session { return [session] }
        return children.flatMap(\.leaves)
    }

    /// This leaf's width in a row `total` wide, from the share each side-by-side split above it gives it.
    func width(in total: CGFloat) -> CGFloat {
        guard let parent else { return total }
        let space = parent.width(in: total)
        guard parent.axis == .sideBySide else { return space }
        return (space - PaneView.divider) * (parent.children.first === self ? parent.fraction : 1 - parent.fraction)
    }

    func leaf(for target: ClaudeSession) -> PaneNode? {
        if session === target { return self }
        for child in children { if let found = child.leaf(for: target) { return found } }
        return nil
    }

    /// This leaf becomes a split: its session first, `new` second.
    func split(_ axis: SplitAxis, adding new: ClaudeSession) {
        guard let old = session else { return }
        let first = PaneNode(session: old), second = PaneNode(session: new)
        first.parent = self
        second.parent = self
        session = nil
        self.axis = axis
        fraction = 0.5
        children = [first, second]
    }

    /// Gives equal height to every pane in the top-to-bottom column this leaf ends: the
    /// chain of stacked splits it is the last pane of (each new file pane goes below the
    /// last, which would otherwise halve it each time).
    func evenStack() {
        var top: PaneNode = self
        while let parent = top.parent, parent.axis == .stacked, parent.children.last === top { top = parent }
        var chain: [PaneNode] = []
        var node = top
        while node.session == nil, node.axis == .stacked, node.children.count == 2 {
            chain.append(node)
            node = node.children[1]
        }
        for (i, split) in chain.enumerated() { split.fraction = 1 / CGFloat(chain.count + 1 - i) }
    }

    /// The tree of a host's layout (`PeerLayout`) with each pane's session; nil when a pane has none or the layout is malformed.
    static func build(_ layout: PeerLayout, sessions: [String: ClaudeSession]) -> PaneNode? {
        if let pane = layout.pane { return sessions[pane].map { PaneNode(session: $0) } }
        guard let axis = layout.axis.flatMap(SplitAxis.init(rawValue:)), let fraction = layout.fraction, let parts = layout.parts, parts.count == 2,
              let first = build(parts[0], sessions: sessions), let second = build(parts[1], sessions: sessions) else { return nil }
        return PaneNode(axis: axis, fraction: CGFloat(fraction), first: first, second: second)
    }

    /// Becomes a copy of `other`, when a sibling closes and this split collapses, and when the host's layout replaces the tab's.
    func become(_ other: PaneNode) {
        session = other.session
        axis = other.axis
        fraction = other.fraction
        children = other.children
        for child in children { child.parent = self }
    }

    /// This leaf and `other` trade sessions: every split, axis and fraction stays, so the two panes trade places and sizes.
    func exchange(with other: PaneNode) {
        guard let mine = session, let theirs = other.session else { return }
        session = theirs
        other.session = mine
    }

    /// Removes this leaf; its sibling takes the parent's place.
    /// Returns false when this was the root (nothing left).
    func removeLeaf() -> Bool {
        guard let parent else { return false }
        guard let sibling = parent.children.first(where: { $0 !== self }) else { return false }
        parent.become(sibling)
        return true
    }

    /// Each leaf's rect in the unit square, for directional focus moves.
    func leafRects(in rect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> [(ClaudeSession, CGRect)] {
        if let session { return [(session, rect)] }
        guard children.count == 2 else { return [] }
        let (a, b): (CGRect, CGRect)
        switch axis {
        case .sideBySide:
            let w = rect.width * fraction
            a = CGRect(x: rect.minX, y: rect.minY, width: w, height: rect.height)
            b = CGRect(x: rect.minX + w, y: rect.minY, width: rect.width - w, height: rect.height)
        case .stacked:   // y grows downward here: first child is on top
            let h = rect.height * fraction
            a = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: h)
            b = CGRect(x: rect.minX, y: rect.minY + h, width: rect.width, height: rect.height - h)
        }
        return children[0].leafRects(in: a) + children[1].leafRects(in: b)
    }

    var layout: PaneLayout {
        if let session { return .leaf(session.snapshot) }
        return .split(axis: axis, fraction: fraction, first: children[0].layout, second: children[1].layout)
    }
}

/// One header tab: a split tree of sessions and the pane with keyboard focus.
@MainActor
final class ClaudeTab: ObservableObject {
    /// What the views key the tab by, new at each launch and never changing, unlike `id`.
    let viewID = UUID()
    /// The tab's id (ADR 0032), saved with it. A tab that shows another machine's sessions takes that machine's id for it.
    private(set) var id: UUID
    let root: PaneNode
    @Published private(set) var focused: ClaudeSession
    /// Set with ⌘⇧R; nil follows the focused pane's title.
    @Published var name: String?
    /// File tree on the right (⌘⇧F).
    @Published var showsFiles = false
    let files = FileTree()
    /// The conversations it has held, newest first (`TabHistory`); the model keeps it (`LauncherModel.noteHistories`) and it is saved with the tab.
    var history: [HeldConversation] = []
    /// A Claude of one of its panes died with its turn unfinished while the tab stayed (`sessionExited`). Not saved: a quit forgets it.
    var diedWorking = false
    /// The tab window the tab is in (`TabSurface.id`); nil is a tab in none: a run nobody has opened, or one a file saved before windows held every tab. A tab is in one window at a time, and only `LauncherModel.move` sets this once the
    /// tab is open: the strips list tabs by it and `activate` shows a tab in its window.
    var windowID: UUID?
    /// Layout changed (divider moved); the model saves.
    var onChange: () -> Void = {}
    /// The tab is about to close its panes (its ×, or Done): the model keeps the tab as it is.
    var onClosing: () -> Void = {}
    /// The tab is closing as a whole: the model tells the host of another machine's tab once, in place of each pane doing so (ADR 0034).
    var onEnding: () -> Void = {}
    /// A pane moved by hand (a drop): the model checks the layout lock, runs the change, saves and tells the host (`LauncherModel.movePane`).
    var onMove: (_ moved: ClaudeSession, _ change: () -> Bool) -> Void = { _, change in _ = change() }
    /// A pane of the tab being dragged to another place in it.
    let paneDrag = PaneDrag()
    /// The tab's dividers, grabbed from a zone around each (`DividerGrab`).
    let dividers = DividerGrab()
    /// The pane shown alone in the pane area (⌘⇧↩) while the others are out of the view tree: view state only. The tree, its fractions, the saved
    /// layout and what a host is told stay as they are, so the layout lock does not apply to it, and it is neither saved nor sent. Read `maximizedPane`.
    @Published private(set) var maximized: ClaudeSession?

    init(root: PaneNode, id: UUID = UUID(), focused: ClaudeSession? = nil, name: String? = nil, history: [HeldConversation] = []) {
        self.id = id
        self.root = root
        self.name = name
        self.history = history
        self.focused = focused ?? root.leaves[0]
        paneDrag.tab = self
        dividers.tab = self
    }

    var sessions: [ClaudeSession] { root.leaves }

    /// A run of an automation nobody has opened (option 01 of `prompts-cant-run-on-a-schedule`): kept out of the strip, the session list, the board,
    /// the tab marks and the +N chip, Recent and search's tab rows until the user opens it (`LauncherModel.runOpened`). The list of tabs the model
    /// keeps (`tabs`) still holds it, and everything that looks a pane up, saves, sweeps or notifies reads that one; `shownTabs` is the list for the eye.
    var isHiddenRun: Bool { sessions.contains { $0.record.runUnopened == true } }

    /// The panes by id as a layout names them (lowercase).
    var sessionsByID: [String: ClaudeSession] {
        Dictionary(sessions.map { ($0.id.uuidString.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// The maximized pane, while it is still in the tab and the tab has others to hide.
    var maximizedPane: ClaudeSession? { maximized.flatMap { sessions.count > 1 && contains($0) ? $0 : nil } }

    /// The panes the maximized one hides, for the chip and `panel`.
    var hiddenByMaximize: [ClaudeSession] { maximizedPane.map { shown in sessions.filter { $0 !== shown } } ?? [] }

    /// The Claude panes, in layout order.
    var claudeSessions: [ClaudeSession] { sessions.filter(\.isClaude) }

    /// Whether the tab holds the conversation (any case): in its history, or a Claude pane of it is on it.
    func holds(_ conversation: String) -> Bool {
        TabHistory.holds(conversation, history: history, panes: claudeSessions.map(\.record))
    }

    /// The machine its panes run on; nil is this Mac (`SavedTab.splitByMachine` keeps a tab to one). A tab with one is that machine's tab, which
    /// this Mac shows in the host's layout (ADR 0034).
    var host: String? { sessions.lazy.compactMap(\.record.host).first }

    /// The panes only this Mac has in another machine's tab (`ClaudeSession.isHereOnly`).
    var hereOnlyPanes: [ClaudeSession] { sessions.filter(\.isHereOnly) }
    /// Each of them by pane id with the host pane it came from, as a layout names both.
    var hereOnlyOpeners: [String: String] {
        sessionsByID.compactMapValues { $0.hereOnlyOpener?.uuidString.lowercased() }
    }
    /// How many panes the tab has on its machine: what a move counts.
    var hostPaneCount: Int { sessions.count - hereOnlyPanes.count }
    /// `pane`, or when the host never heard of it, one it has: the one it came from while that is in the tab, else another. What a request to the host names.
    func hostKnown(_ pane: ClaudeSession) -> ClaudeSession {
        guard let opener = pane.hereOnlyOpener else { return pane }
        return sessions.first { $0.id == opener } ?? sessions.first { !$0.isHereOnly } ?? pane
    }
    /// `pane` is the host's last in a tab with panes of this Mac's own, which go when it does: left alone they would be a tab of this Mac's.
    func isLastOnHost(_ pane: ClaudeSession) -> Bool {
        !pane.isHereOnly && !hereOnlyPanes.isEmpty && sessions.allSatisfy { $0 === pane || $0.isHereOnly }
    }

    /// Whether this Mac is in control of the tab on its host: every running Claude and terminal pane names it, as the host's listing last said
    /// or a take over or a start just made it. Saved, and corrected by the next listing.
    var inControl = false
    /// Why this Mac can't change the tab's layout (split, close a pane, move a divider, rename it), or nil when it can. Set by the model.
    var layoutLock: () -> String? = { nil }

    /// A tab made for a session the user asked a paired Mac to resume takes the id of the tab the host puts it in, once: a later pane
    /// joining it names another host tab, which it ignores.
    var awaitsHostTab = false

    func adopt(_ hostTab: UUID) {
        guard awaitsHostTab else { return }
        awaitsHostTab = false
        id = hostTab
    }

    /// The id the host's listing gives the tab (`LauncherModel.followHostTabs`).
    func take(_ hostTab: UUID) {
        awaitsHostTab = false
        id = hostTab
    }

    /// The tab as it is saved.
    var saved: SessionStore.SavedTab {
        // Not this Mac's own panes in another machine's tab: a restart, and a card of the closed tab, have the host's alone.
        let here = Set(hereOnlyPanes.map(\.id)), layout = root.layout
        return SessionStore.SavedTab(id: id, layout: layout.pruned { !here.contains($0.id) } ?? layout, focused: focused.id, name: name, showsFiles: showsFiles ? true : nil,
                              history: history.isEmpty ? nil : history, inControl: inControl && host != nil ? true : nil, window: windowID)
    }

    /// Done on it asks first while any Claude session in it is working or has background work (`Turn.asksBeforeDone`).
    var asksBeforeDone: Bool { claudeSessions.contains(where: \.asksBeforeDone) }

    /// What a pane is called in this tab (the tab's name when it has one pane), which the sign of its screen tools shows (`ScreenAccess`).
    func boardTitle(of pane: ClaudeSession) -> String { sessions.count == 1 ? name ?? pane.label : pane.label }

    func contains(_ session: ClaudeSession) -> Bool { root.leaf(for: session) != nil }

    /// Focus moved to this pane from another (`focus`): the model tells a pane a session opened that it is the user's now.
    var onFocus: (ClaudeSession) -> Void = { _ in }

    /// ⌘⇧↩: the focused pane takes the whole pane area, or the split comes back as it was. False when the tab has one pane and nothing to restore.
    /// The other panes' views leave the tree as a tab's do when another tab shows: their sessions run on and their terminals keep their sizes, since a
    /// view out of a window fits nothing (`HostContainer`).
    @discardableResult
    func toggleMaximize() -> Bool {
        if maximized != nil {
            restore()
            return true
        }
        guard sessions.count > 1 else { return false }
        dividers.release()
        dividers.frames = [:]
        maximized = focused
        return true
    }

    /// The whole split shows again, with the same tree and divider sizes. Whatever shows, adds, moves or closes a pane starts with it.
    func restore() {
        guard maximized != nil else { return }
        maximized = nil
    }

    func focus(_ session: ClaudeSession) { focus(session, clicked: false) }

    /// `clicked` is a mouse-down in the pane, not yet delivered to it: see `ClaudeSession.focusForClick`.
    func focus(_ session: ClaudeSession, clicked: Bool) {
        guard select(session) else { return }
        if clicked { return session.focusForClick() }
        DispatchQueue.main.async { session.focus() }
    }

    /// Makes `session` the focused pane without giving it the keyboard: for a window about to be brought forward, which focuses its tab's focused pane once. False when it is not in the tab.
    @discardableResult
    func select(_ session: ClaudeSession) -> Bool {
        guard contains(session) else { return false }
        // Focus on a hidden pane would leave it invisible: the split comes back first.
        if maximized !== session { restore() }
        if focused !== session {
            focused = session
            onFocus(session)
        }
        return true
    }

    func split(_ axis: SplitAxis, adding new: ClaudeSession) {
        restore()
        root.leaf(for: focused)?.split(axis, adding: new)
        focus(new)
    }

    /// How the tab's panes are ended.
    enum Closing {
        /// The tab's ×, or Done on this Mac's own tab: as ⌘W would one by one, and another machine's host is told once (`onEnding`).
        case byUser
        /// The host of another machine's tab took a Done (ADR 0045) and closed the sessions itself: it is told nothing more.
        case hostTookDone
        /// Another Mac or device asked for a Done of this Mac's tab (ADR 0045): no question, even on a card.
        case askedByPeer
    }

    /// Ends every pane; the last one to go closes the tab.
    func close(_ how: Closing = .byUser) {
        onClosing()
        if how == .byUser { onEnding() }
        for session in sessions {
            switch how {
            case .byUser: session.end()
            case .hostTookDone:
                session.endsWithTab = true
                session.end()
            case .askedByPeer: session.endForPeer()
            }
        }
    }

    /// Splits `target`'s pane without moving focus (a file pane stacking under the file column).
    func add(_ new: ClaudeSession, beside target: ClaudeSession, _ axis: SplitAxis) {
        restore()   // or the new pane would be out of sight
        root.leaf(for: target)?.split(axis, adding: new)
        objectWillChange.send()   // the strip measures the pane count
    }

    /// Closes a pane. Returns false when it was the last one (the tab is now empty). With `focusing` off the
    /// neighbour is only made the tab's focused pane: its view isn't on screen to take keyboard focus.
    func remove(_ session: ClaudeSession, focusing: Bool = true) -> Bool {
        guard let leaf = root.leaf(for: session) else { return true }
        guard let parent = leaf.parent,
              let sibling = parent.children.first(where: { $0 !== leaf }) else { return false }
        // The maximized pane closing brings the split back, with a neighbour focused. A hidden pane closing leaves the split as it is (`maximizedPane`
        // lets go by itself once no other pane is left).
        if maximized === session { restore() }
        // Focus goes to the pane that grows into the space: the sibling, or if the sibling
        // is itself split, its pane right next to the closed one.
        let first = parent.children.first === leaf
        let toward: PaneDirection = switch parent.axis {
        case .sideBySide: first ? .right : .left
        case .stacked: first ? .down : .up
        }
        let candidates = sibling.leaves
        let next = neighbor(of: session, toward, among: candidates) ?? candidates.first
        guard leaf.removeLeaf() else { return false }
        if sessions.count < 2 { restore() }
        objectWillChange.send()   // the strip measures the pane count, and the maximized chip counts the hidden ones
        if focused === session, let next = next ?? sessions.first {
            // Now as well as a turn later: a key typed straight after the close must not find the closed pane still holding the keyboard.
            if focusing {
                if !next.keyboardIsInAField(after: session) { focus(next) } else { select(next) }
                next.takeKeyboard(from: session, in: session.shownWindow)
            } else {
                focused = next
            }
        }
        return true
    }

    /// `a` and `b` trade places in the tree; the splits, and so the sizes, stay where they are. False when either is not in the tab or they are one.
    /// Focus stays on the pane that had it: its new container takes the keyboard a turn later (`TerminalHost`).
    @discardableResult
    func swap(_ a: ClaudeSession, _ b: ClaudeSession) -> Bool {
        guard a !== b, let first = root.leaf(for: a), let second = root.leaf(for: b) else { return false }
        restore()
        first.exchange(with: second)
        return true
    }

    /// Lays the tab out as its host does (`layout`), with `sessions` by pane id; a pane of the tab that the layout has no place for (one
    /// that is closing) goes beside the last. Focus stays where it was if that pane is still in the tab.
    func rearrange(to layout: PeerLayout, using sessions: [String: ClaudeSession]) {
        guard let node = PaneNode.build(layout.addingMissing(sessions.keys.sorted()), sessions: sessions) else { return }
        // The same panes placed or sized otherwise (a host's divider, a rename, its file tree) leave a maximized pane alone; a pane come or gone doesn't.
        let before = Set(root.leaves.map(\.id))
        root.become(node)
        if Set(root.leaves.map(\.id)) != before { restore() }
        if !contains(focused), let first = root.leaves.first { focused = first }
    }

    /// Nearest pane past the focused pane's edge in `direction`, among those overlapping it
    /// on the other axis; ties go to the one most in line with it.
    func neighbor(of session: ClaudeSession? = nil, _ direction: PaneDirection,
                  among allowed: [ClaudeSession]? = nil) -> ClaudeSession? {
        let from = session ?? focused
        let rects = root.leafRects().filter { s, _ in s === from || allowed?.contains { $0 === s } ?? true }
        guard let r = rects.first(where: { $0.0 === from })?.1 else { return nil }
        let eps: CGFloat = 0.0001
        func overlap(_ a0: CGFloat, _ a1: CGFloat, _ b0: CGFloat, _ b1: CGFloat) -> Bool { min(a1, b1) - max(a0, b0) > eps }
        return rects
            .filter { $0.0 !== from }
            .compactMap { s, o -> (ClaudeSession, CGFloat, CGFloat)? in
                switch direction {
                case .left where o.maxX <= r.minX + eps && overlap(o.minY, o.maxY, r.minY, r.maxY):
                    return (s, r.minX - o.maxX, abs(o.midY - r.midY))
                case .right where o.minX >= r.maxX - eps && overlap(o.minY, o.maxY, r.minY, r.maxY):
                    return (s, o.minX - r.maxX, abs(o.midY - r.midY))
                case .up where o.maxY <= r.minY + eps && overlap(o.minX, o.maxX, r.minX, r.maxX):
                    return (s, r.minY - o.maxY, abs(o.midX - r.midX))
                case .down where o.minY >= r.maxY - eps && overlap(o.minX, o.maxX, r.minX, r.maxX):
                    return (s, o.minY - r.maxY, abs(o.midX - r.midX))
                default:
                    return nil
                }
            }
            .min { ($0.1, $0.2) < ($1.1, $1.2) }?
            .0
    }
}

// MARK: - Views

/// Renders a split tree: leaves are terminals, splits are two panes and a draggable divider.
struct PaneView: View {
    @ObservedObject var node: PaneNode
    @ObservedObject var tab: ClaudeTab

    static let divider: CGFloat = 7
    static let minPane = CGSize(width: 220, height: 110)

    var body: some View {
        if let session = node.session {
            // Keyed by the session, so a place that comes to show another one (a move, a split closing, a host's layout) gets a whole new view:
            // the container, a card's frozen screen, which binds its session when made, and an address being typed.
            TerminalLeaf(session: session, tab: tab)
                .id(session.id)
        } else if node.children.count == 2 {
            GeometryReader { geo in
                let sideBySide = node.axis == .sideBySide
                let total = (sideBySide ? geo.size.width : geo.size.height) - Self.divider
                let first = (total * node.fraction).rounded()
                let layout = sideBySide ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    PaneView(node: node.children[0], tab: tab)
                        .frame(width: sideBySide ? first : nil, height: sideBySide ? nil : first)
                    // Moved from the event monitor (`DividerGrab`), which has the pointer over a zone around it.
                    SplitDivider(node: node, grab: tab.dividers, sideBySide: sideBySide, space: node.id, span: sideBySide ? geo.size.width : geo.size.height)
                        .id(node.id)
                    PaneView(node: node.children[1], tab: tab)
                }
            }
            .coordinateSpace(name: node.id)
        }
    }
}

struct TerminalLeaf: View {
    @ObservedObject var session: ClaudeSession
    @ObservedObject var tab: ClaudeTab
    /// The ring is the accent in the window that has the keyboard, and a light grey (the pane is dark in both appearances) in the others.
    @Environment(\.surfaceHasKeyboard) private var keyed
    @State private var hovering = false
    /// What a web or file pane's bar takes at the pane's top: its 26 pt and the 4 pt under it (`AddressBar`, `FileBar`).
    private static let barRow: CGFloat = 30

    var body: some View {
        // A maximized pane is the only one in sight: no focus ring, and no grip to drag it by.
        let split = tab.root.session == nil && tab.maximizedPane == nil
        Group {
            if session.staysOnHost {
                RemotePaneCard(session: session) { tab.focus(session) }
            } else if session.isWeb {
                VStack(spacing: 0) {
                    AddressBar(session: session)
                    if session.appExited {
                        AppExitedView(session: session) { tab.focus(session) }
                    } else {
                        TerminalHost(session: session, focused: tab.focused === session)
                    }
                }
                .padding(4)
            } else if session.isFile {
                VStack(spacing: 0) {
                    FileBar(session: session)
                    TerminalHost(session: session, focused: tab.focused === session)
                }
                .padding(4)
            } else {
                terminal
            }
        }
        .background(Color(nsColor: NSColor(white: 0.1, alpha: 1)))
        // Focus ring sits in the padding, never over the terminal itself.
        .overlay {
            if split && tab.focused === session {
                Rectangle().strokeBorder(keyed ? Color.accentColor.opacity(0.55) : Color(white: 1, opacity: 0.3), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
        // Terminals have no bar to put it in: their × shows over the corner while hovered, and a Claude pane's
        // Restart and Done beside it. The question Done or Restart asks of a working session stays until it is answered.
        .overlay(alignment: .topTrailing) {
            // Every box in this corner is dark in both appearances, so what is drawn on it is drawn as in the dark one: text that followed a
            // light appearance was dark on dark. Set here and not on the pane, where it could reach the page a web pane shows.
            Group {
                if session.askingEnd {
                    EndTerminalQuestion(host: session.hostName ?? "the host", confirm: session.endTerminal, keep: session.keepTerminal)
                        .frame(width: 230)
                        .background(Color(nsColor: NSColor(white: 0.14, alpha: 1)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(6)
                } else if let kind = session.asking {
                    WorkingSessionQuestion(kind: kind, turn: session.turn?.turn, background: session.turn?.background ?? BackgroundWork(),
                                           confirm: kind == .done ? session.onDone : session.onRestart, keep: { session.asking = nil })
                        .frame(width: 230)
                        .background(Color(nsColor: NSColor(white: 0.14, alpha: 1)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .padding(6)
                } else if session.restartFailure != nil || session.splitRefusal != nil || !session.downloads.isEmpty {
                    // On a pane with a bar the notes sit under the bar, whose buttons they covered; a page's downloads each have a note of their own.
                    VStack(spacing: 6) {
                        if let failure = session.restartFailure ?? session.splitRefusal {
                            PaneNote(text: failure, dismiss: session.dismissNote)
                        }
                        ForEach(session.downloads) { download in
                            PaneNote(text: download.line, dismiss: { session.dismissDownload(download.id) }) {
                                DownloadNoteDetail(download: download)
                            }
                        }
                    }
                    .padding(6)
                    .padding(.top, session.isWeb || session.isFile ? Self.barRow : 0)
                } else if hovering && !session.isWeb && !session.isFile && !session.staysOnHost {
                    HStack(spacing: 2) {
                        if session.canRestart { RestartButton(action: session.onRestart) }
                        if session.isClaude { DoneButton(action: session.onDone) }
                        CloseButton(help: CloseButton.paneHelp) { session.endByHand() }
                    }
                    .padding(2)
                    .background(Color(nsColor: NSColor(white: 0.18, alpha: 0.95)),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .padding(6)
                }
            }
            .environment(\.colorScheme, .dark)
        }
        // Grabbed by the grip at its top centre to move the pane (`PaneDrag`). Every pane has one, a tab's only pane included: it can be dragged into another tab or a window of its own.
        // A maximized pane has none (the one pane in sight, whose tab holds others).
        .overlay(alignment: .top) {
            if tab.maximizedPane == nil { PaneGrip(session: session, drag: tab.paneDrag, hovering: hovering) }
        }
        .onHover { inside in
            hovering = inside
            CursorTrace.grip("pane hover \(inside ? "in" : "out") pane=\(session.id.uuidString.prefix(4)) maximized=\(tab.maximizedPane != nil ? "yes" : "no") \(CursorTrace.focusFields())")
        }
        .reportsPaneFrame(of: session)
    }

    @ViewBuilder private var terminal: some View {
        switch session.away {
        case .controlled(let mac):
            FrozenPane(session: session, mac: mac, focused: tab.focused === session) { tab.focus(session) }
        case .some(let card):
            HostCard(session: session, card: card) { tab.focus(session) }
        case nil:
            TerminalHost(session: session, focused: tab.focused === session)
                .padding(.leading, 8)
                .padding(.trailing, 3)
                .padding(.vertical, 5)
        }
    }
}

/// A note over a pane: why a split or a restart was refused, or a page's download. A fixed pair, light text on a dark box with its own edge: the
/// box is dark in both appearances, so text that followed the appearance was near-black on it in light (seen 2026-12-02), and the pane under it may
/// be a black terminal or a white page. A click anywhere on it, off its buttons, puts it away.
struct PaneNote<Detail: View>: View {
    let text: String
    let dismiss: () -> Void
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(Color(white: 0.93))
                .fixedSize(horizontal: false, vertical: true)
            detail()
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .frame(width: 230, alignment: .leading)
        .background(Color(nsColor: NSColor(white: 0.14, alpha: 1)), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(white: 1, opacity: 0.22), lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture(perform: dismiss)
        .help("Click to dismiss")
    }
}

extension PaneNote where Detail == EmptyView {
    init(text: String, dismiss: @escaping () -> Void) {
        self.init(text: text, dismiss: dismiss) { EmptyView() }
    }
}

/// Under a download's line: how far it has come, Cancel while it runs, and Show in Finder once it is saved.
struct DownloadNoteDetail: View {
    let download: PageDownload

    var body: some View {
        if let fraction = download.fraction {
            ProgressView(value: fraction)
                .progressViewStyle(.linear)
                .controlSize(.small)
        }
        if download.cancel != nil || download.file != nil {
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                if let cancel = download.cancel {
                    Button(action: cancel) { Text("Cancel").font(.system(size: 11.5)) }
                }
                if let file = download.file {
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { Text("Show in Finder").font(.system(size: 11.5)) }
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
    }
}

/// The question ⌘W asks of a terminal of another machine's tab, in the pane: closing it ends the terminal there.
struct EndTerminalQuestion: View {
    let host: String
    let confirm: () -> Void
    let keep: () -> Void

    var body: some View {
        let accent = Theme.sourceColor("terminal")
        VStack(alignment: .leading, spacing: 6) {
            (Text("This ends the terminal on \(host). ") + Text("End it?").bold().foregroundColor(accent))
                .font(.system(size: 11.5))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 5) {
                Spacer(minLength: 0)
                Button(action: confirm) { Text("End it").font(.system(size: 11.5, weight: .semibold)) }
                Button(action: keep) { Text("Keep").font(.system(size: 11.5)) }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(accent.opacity(0.5), lineWidth: 1))
    }
}

/// What a Claude pane shows while its session's host can't be reached, or has lost the session: no
/// screen to draw, and nothing here ends the session. Reconnect and Retry ask the host now; the pane
/// also asks by itself every few seconds. (A session another Mac controls shows `FrozenPane` instead.)
struct HostCard: View {
    @ObservedObject var session: ClaudeSession
    let card: ClaudeSession.Away
    /// A click focuses the pane: the mouse monitor only knows terminal, web and file views.
    let onClick: () -> Void

    var body: some View {
        // `.controlled` is `FrozenPane`'s, never this card's.
        if let text {
            VStack(spacing: 8) {
                Image(systemName: "desktopcomputer")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                Text(text.title).font(.system(size: 13, weight: .semibold))
                Text(text.detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                if let action = text.action {
                    Button(session.reconnecting ? "Asking…" : action) { session.reconnect() }
                        .controlSize(.small)
                        .disabled(session.reconnecting)
                        .padding(.top, 4)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: NSColor(white: 0.1, alpha: 1)))
            // Drawn as in the dark appearance, as `AppExitedView` is.
            .environment(\.colorScheme, .dark)
            .contentShape(Rectangle())
            .simultaneousGesture(TapGesture().onEnded(onClick))
        }
    }

    /// What the card says, and the button it offers if any.
    private var text: (title: String, detail: String, action: String?)? {
        let mac = session.hostName ?? "the host"
        let kept = session.runsOnText + "."
        switch card {
        case .lost(let reason):
            return ("Lost connection to \(mac)", (reason.map { $0 + "\n" } ?? "") + "Nothing was ended. " + kept, "Reconnect")
        case .offline(let reason):
            return ("\(mac) isn't reachable", (reason.map { $0 + "\n" } ?? "") + "Nothing was ended. " + kept, "Retry")
        case .resumeFailed(let reason):
            return ("Couldn't resume on \(mac)", reason + "\nThe session isn't running on \(mac) right now.", "Retry")
        case .resuming:
            return ("Resuming on \(mac)…", "\(mac)'s Varnick is starting the session again with --resume.", nil)
        case .unavailable:
            return ("\(session.label) isn't running on \(mac)", session.unavailableNote ?? "Nothing is running for this pane there.", "Start")
        case .controlled:
            return nil
        }
    }
}

/// Web pane address bar: shows the page; ⌘L (or a new pane) edits it, ↩ loads, esc cancels.
struct AddressBar: View {
    @ObservedObject var session: ClaudeSession
    /// Under this width a shared page's words are symbols, and its arrows go, so the address keeps room.
    private static let narrow: CGFloat = 380, narrowest: CGFloat = 240
    @State private var width: CGFloat = narrow

    var body: some View {
        HStack(spacing: width < Self.narrow ? 6 : 8) {
            Image(systemName: "globe").font(.system(size: 11)).foregroundStyle(Theme.sourceColor("web"))
            if session.editingAddress {
                AddressFieldHost(session: session)
            } else {
                Text(session.record.url ?? "")
                    .foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { session.editAddress() }
            }
            // Another machine's page: whose it is, and the switch to this Mac's own copy and back (ADR 0064).
            if session.showsShared, width >= Self.narrowest {
                Button { session.sharedCommand("back") } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).disabled(session.sharedHistory?.back != true).help("Back")
                Button { session.sharedCommand("forward") } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).disabled(session.sharedHistory?.forward != true).help("Forward")
            }
            if session.canShare {
                let title = session.showsShared ? "Use my own copy" : "Show \(session.hostName ?? "the host")'s page"
                Button { session.useOwnCopy(session.showsShared) } label: {
                    if width < Self.narrow {
                        Image(systemName: session.showsShared ? "laptopcomputer" : "rectangle.on.rectangle").accessibilityLabel(title)
                    } else {
                        Text(title)
                    }
                }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize()
                    .help(session.showsShared ? "Use my own copy: this is \(session.hostName ?? "the host")'s own page, and this loads one on this Mac" : "Show the page as it is on \(session.hostName ?? "the host") again")
            }
            // The page's zoom while it isn't 100%; a click puts it back.
            if let zoom = PageZoom.label(session.pageZoom) {
                Button { session.zoomPage(.reset) } label: { Text(zoom).font(.system(size: 11.5).monospacedDigit()) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(Settings.shared.combo(.fontReset).map { "Zoom back to 100% (\($0.label))" } ?? "Zoom back to 100%")
            }
            Button { session.reload() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Reload")
            CloseButton(help: CloseButton.paneHelp) { session.endByHand() }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(Theme.tileFill, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The bar is drawn on the pane's ground, dark in both appearances, so its text and fill are the dark appearance's: in light the
        // address was dark on a dark bar (seen 2026-12-02).
        .environment(\.colorScheme, .dark)
        .padding(.bottom, 4)
    }
}

/// The field of a web pane's address bar. The session's own, as its page is: what is typed in it, and where, outlast the bar, which is built again
/// when the pane beside it goes.
final class AddressField: NSTextField, NSTextFieldDelegate {
    private weak var session: ClaudeSession?
    /// Where the typing was when it last gave up the keyboard. Nil selects all, as a field just opened does.
    private var selection: NSRange?
    /// It takes the keyboard where it shows next, unless another field has it by then: it had it when it was taken down, or its pane took over
    /// before it was up.
    private var owesKeyboard = false

    init(session: ClaudeSession) {
        self.session = session
        super.init(frame: .zero)
        delegate = self
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        font = .systemFont(ofSize: 12)
        textColor = .labelColor
        placeholderString = "localhost:3000 or a URL"
        usesSingleLineMode = true
        cell?.wraps = false
        cell?.isScrollable = true
        // Dark in both appearances, as the bar is (`AddressBar`).
        appearance = NSAppearance(named: .darkAqua)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// Holds `address`, all of it selected when it next has the keyboard.
    func open(_ address: String) {
        stringValue = address
        selection = nil
    }

    /// Takes the keyboard, now or where it shows next.
    func takeKeys() {
        guard let window else { return owesKeyboard = true }
        if currentEditor() == nil { window.makeFirstResponder(self) }
    }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { session?.pageHadKeysLast = false }
        if took, let selection { currentEditor()?.selectedRange = selection }
        return took
    }

    override func textDidEndEditing(_ notification: Notification) {
        selection = currentEditor()?.selectedRange
        super.textDidEndEditing(notification)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        // Taken down while being typed in: the bar is being built again, or its tab is no longer shown. Ending the edit here keeps the text.
        if currentEditor() != nil, session?.editingAddress == true {
            owesKeyboard = true
            window?.makeFirstResponder(nil)
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard owesKeyboard, let window else { return }
        owesKeyboard = false
        // Never from another field: the rest of a tab's name would be typed here, and its ↩ would open it as an address.
        if (window.firstResponder as? NSTextView)?.isFieldEditor != true, session?.pageHadKeysLast != true { window.makeFirstResponder(self) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard let session else { return false }
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            session.load(textView.string)
        case #selector(NSResponder.cancelOperation(_:)):
            if !(session.record.url ?? "").isEmpty { session.editingAddress = false; session.focus() }
        default:
            return false
        }
        return true
    }
}

/// Shows the session's address field, in the newest of the bars built for it (as `TerminalHost` does its content).
private struct AddressFieldHost: NSViewRepresentable {
    let session: ClaudeSession

    func makeNSView(context: Context) -> Box {
        let box = Box(session: session)
        session.addressBox = box
        box.adopt()
        return box
    }

    func updateNSView(_ box: Box, context: Context) { box.adopt() }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: Box, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: session.makeAddressField().intrinsicContentSize.height)
    }

    static func dismantleNSView(_ box: Box, coordinator: ()) {
        if box.session?.addressBox === box { box.session?.addressBox = nil }
    }

    final class Box: NSView {
        weak var session: ClaudeSession?

        init(session: ClaudeSession) {
            self.session = session
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not from a nib") }

        /// Puts the field in this box, if this is the one that claimed it. A box on screen takes a field whose claimant was discarded.
        func adopt() {
            guard let session else { return }
            if session.addressBox == nil, window != nil { session.addressBox = self }
            guard session.addressBox === self else { return }
            let field = session.makeAddressField()
            guard field.superview !== self else { return }
            // Not before this box is on screen: taken out of the window it has no keyboard until the box is up, and a key in between is lost.
            guard window != nil || field.window == nil else { return }
            let typing = field.currentEditor() != nil
            field.removeFromSuperview()
            field.frame = bounds
            field.autoresizingMask = [.width, .height]
            addSubview(field)
            // The move itself takes the keyboard from it.
            if typing { window?.makeFirstResponder(field) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window != nil { adopt() }
        }

        override func layout() {
            super.layout()
            subviews.first?.frame = bounds
        }
    }
}

/// An app pane whose server exited: what it printed, so a crash on start can be read.
struct AppExitedView: View {
    @ObservedObject var session: ClaudeSession
    /// A click focuses the pane: the mouse monitor only knows terminal, web and file views.
    let onClick: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let reload = Settings.shared.combo(.webReload).map { " (\($0.label))" } ?? ""
            Text("\(session.label) exited. Reload\(reload) to run it again.")
                .font(.system(size: 13, weight: .medium))
            if FirstRun.bunIsMissing(appOutput: session.appOutput) {
                Text(FirstRun.bunNotFoundLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.caution)
                    .textSelection(.enabled)
            }
            ScrollView {
                Text(session.appOutput.isEmpty ? "It printed nothing." : session.appOutput)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: NSColor(white: 0.1, alpha: 1)))
        // The card's ground is dark in both appearances, so it is drawn as in the dark one: in light its text was near-black on it.
        .environment(\.colorScheme, .dark)
        .simultaneousGesture(TapGesture().onEnded(onClick))
    }
}

/// The × on header tabs and panes: the mouse's ⌘W.
struct CloseButton: View {
    let help: String
    let action: () -> Void
    @State private var hovering = false

    static var paneHelp: String {
        Settings.shared.combo(.endPane).map { "Close pane (\($0.label))" } ?? "Close pane"
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 8.5, weight: .bold))
                .frame(width: 16, height: 16)
                .background(hovering ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(help)
        .onHover { hovering = $0 }
    }
}

/// In the tab's header while a pane is maximized: how many panes are out of sight, still running. A click brings the split back, as the key does.
struct MaximizedChip: View {
    @ObservedObject var tab: ClaudeTab
    @ObservedObject private var settings = Settings.shared

    var body: some View {
        let hidden = tab.hiddenByMaximize.count
        if hidden > 0 {
            Button {
                tab.restore()
                tab.focus(tab.focused)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left").font(.system(size: 9, weight: .bold))
                    Text("\(hidden) hidden")
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .frame(height: 22)
                .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .layoutPriority(1)
            .help("This pane is maximized: \(hidden) other pane\(hidden == 1 ? " is" : "s are") hidden and still running. Click to bring the split back"
                  + (settings.combo(.maximizePane).map { " (\($0.label))" } ?? "") + ".")
        }
    }
}

/// Done on a Claude pane: the mouse's Mark tab done key.
struct DoneButton: View {
    /// Room a bar that runs under the corner leaves for Done and ×.
    static let reserved: CGFloat = 96
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "checkmark").font(.system(size: 8.5, weight: .bold))
                Text("Done").font(.system(size: 11))
            }
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(hovering ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(Settings.shared.combo(.doneSession).map { "Mark tab done (\($0.label))" } ?? "Mark tab done")
        .onHover { hovering = $0 }
    }
}

/// Restart on a Claude pane: the mouse's Restart session key.
struct RestartButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: "arrow.clockwise").font(.system(size: 8.5, weight: .bold))
                Text("Restart").font(.system(size: 11))
            }
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(hovering ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help(Settings.shared.combo(.restartSession).map { "Restart session, resuming it (\($0.label))" } ?? "Restart session, resuming it")
        .onHover { hovering = $0 }
    }
}

/// Real space between panes, 7 pt, drawn with an accent line while the pointer is over its grab zone or drags it. It takes no events itself: the
/// event monitor does (`DividerGrab`), since the panes beside it would answer a pointer a few points off it, and report where it is.
struct SplitDivider: View {
    let node: PaneNode
    @ObservedObject var grab: DividerGrab
    let sideBySide: Bool
    /// Coordinate space of the enclosing split, so the divider says where its split starts.
    let space: UUID
    /// The split's length along its axis.
    let span: CGFloat

    var body: some View {
        ZStack {
            Color(nsColor: NSColor(white: 0.1, alpha: 1))
            Theme.hairline
                .frame(width: sideBySide ? 1 : nil, height: sideBySide ? nil : 1)
            if grab.lit == node.id {
                Theme.dividerLit
                    .frame(width: sideBySide ? 3 : nil, height: sideBySide ? nil : 3)
                    .clipShape(Capsule())
            }
        }
        .frame(width: sideBySide ? PaneView.divider : nil, height: sideBySide ? nil : PaneView.divider)
        .background(GeometryReader { geo in
            let gap = geo.frame(in: .named(PaneDrag.space)), inSplit = geo.frame(in: .named(space))
            Color.clear.preference(key: DividerFrames.self, value: [node.id: DividerFrame(
                id: node.id, gap: gap, origin: CGPoint(x: gap.minX - inSplit.minX, y: gap.minY - inSplit.minY), span: span, sideBySide: sideBySide)])
        })
        .allowsHitTesting(false)
    }
}
