import AppKit
import SwiftUI
import VarnickPeer

// Spaces (option 06 of `tabs-tied-to-one-window`, slice (a)): several named sets of tab windows, one on screen. A switch orders one Space's windows out and another's in, and every session
// runs on. The rules that need no window are `Spaces` in VarnickPeer (checked by `make check-windows`); this orders
// windows, keys them and draws. Where-it-breaks.md, Windows, has what a change here must keep.

extension LauncherModel {
    // MARK: What there is

    var currentSpace: Space { spaces.first { $0.id == currentSpaceID } ?? spaces[0] }

    /// The tab windows of a Space, in creation order (the ⌘` order).
    func windows(in space: UUID?) -> [TabSurface] { windowSurfaces.filter { $0.space == space } }
    var currentSpaceWindows: [TabSurface] { windows(in: currentSpaceID) }

    func spaceName(of surface: TabSurface) -> String { spaces.first { $0.id == surface.space }?.name ?? currentSpace.name }

    /// The stage is over every Space (it is no window of one); a tab window is in its own.
    func isInCurrentSpace(_ surface: TabSurface) -> Bool { surface.isStage || surface.space == currentSpaceID }

    /// The name of the Space `tab` lives on when it is not the one on screen: what a session's `show` and `find_open` refuse with, since no tool switches Space.
    func otherSpaceName(of tab: ClaudeTab) -> String? {
        let home = surface(of: tab)
        return isInCurrentSpace(home) ? nil : spaceName(of: home)
    }

    static func otherSpaceRefusal(_ name: String) -> String { "That tab is on the Space \(name), which isn't showing: ask the user" }

    // MARK: Switching

    /// Switches to Space `id` and gives the keyboard to `keying`, else the window last keyed there (`Spaces.switching`). With Varnick hidden only the Space changes.
    /// The Space left goes if it has no window (`removeEmptySpace`), so none is left empty by a switch; `removeEmptySpace`'s own switch passes false, since it is deleting that Space itself.
    func switchSpace(to id: UUID, keying requested: TabSurface? = nil, pruningTheOneLeft prune: Bool = true) {
        guard id != currentSpaceID, spaces.contains(where: { $0.id == id }) else { return }
        let up = VarnickShown.isUp
        // Read before the overlay closes: ordering out the window that has the keyboard hands it to another window.
        let keyedHere = lastKeyed
        let leaving = currentSpaceID
        tabDrag.cancel()
        for tab in tabs { tab.paneDrag.cancel() }
        closeSearchOverlay()
        // The launcher is no longer aimed at a window of the Space left: a prompt would open there and switch back. A rename ends without taking the keyboard.
        searchTarget = nil
        endSpaceRename(refocusing: false)
        // A tab's rename is cancelled, as losing focus cancels it (`RenameField`): left set, it would make Panel access refuse every key.
        renamingTab = nil
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        let located = windowSurfaces.compactMap { surface -> (id: UUID, space: UUID)? in
            guard let window = surface.id, let space = surface.space else { return nil }
            return (window, space)
        }
        let there = keyedInSpace[id].map { $0.id.map { Spaces.Place.window($0) } ?? .panel }
        let plan = Spaces.switching(to: id, windows: located, lastKeyed: there, panelExists: false)
        if up { for window in plan.out { windowSurfaces.first { $0.id == window }?.window?.orderOut(nil) } }
        // AppKit hands the keyboard on as a window goes: the window it was in is where a switch back gives it.
        keyedInSpace[leaving] = keyedHere
        currentSpaceID = id
        // Their display may have gone or come back while they were out: they show where the rule puts them now.
        replaceWindows()
        var target = requested
        if target == nil {
            if case .window(let window)? = plan.keyboard { target = windowSurfaces.first { $0.id == window } } else { target = stageSurface }
        }
        keyedInSpace[id] = target
        saveSessions()
        if up {
            for window in plan.in where window != target?.id { windowSurfaces.first { $0.id == window }?.window?.orderFrontRegardless() }
        }
        showSpace(target ?? stageSurface)
        moveCardOverlay(to: target ?? stageSurface)
        if prune { removeEmptySpace(leftBy: leaving) }
    }

    /// `activate`'s switch: a tab to be shown in a window of another Space switches there first. Nothing else switches Space for a tab (a session's `show` refuses instead).
    func switchSpace(toShow surface: TabSurface) {
        if let space = surface.space, space != currentSpaceID { switchSpace(to: space, keying: surface) }
    }

    /// A new Space named `typed` (the launcher's `:`) or, with none, "Space n" (the menu): made and switched to at once, with one blank window filling the display of the window the
    /// launcher was asked from, else the key window's, else the main display, with the keyboard. False when the name is another Space's.
    @discardableResult
    func makeSpace(named typed: String?) -> Bool {
        // A switch makes another window key, which would cancel the Quit card: nothing while a card is asked, as ⌃⌥ digit and the menu's switch do.
        guard !cardIsUp else {
            NSSound.beep()
            return false
        }
        let typedName = typed.map(Spaces.normalized) ?? ""
        let name = typedName.isEmpty ? Spaces.nextName(among: spaces) : typedName
        guard !Spaces.isTaken(name, among: spaces) else {
            NSSound.beep()
            return false
        }
        // Read before the launcher's overlay closes with the switch.
        let up = VarnickShown.isUp
        let asked = (overlaySurface ?? searchTarget).flatMap { displayID(of: $0) }
        let key = up ? displayID(of: keySurface) : nil
        let display = Spaces.displayForNewSpace(askedFrom: asked, key: key, among: Self.currentDisplays())
        let space = Space(id: UUID(), name: name)
        spaces.append(space)
        switchSpace(to: space.id)
        if let display {
            // The switch brought up the launcher over the main display, as it does for any Space with no window: the blank window takes its place.
            closeSearchOverlay()
            showSpace(openWindow(on: display))
        }
        saveSessions()
        return true
    }

    // MARK: The `:` list

    static let spacePrefix = ":"
    static let spaceRowHeight: CGFloat = 44

    /// The rows for what is typed after `:` (`Spaces.rows`).
    var spaceRows: [Spaces.Row] { Spaces.rows(for: String(query.dropFirst(Self.spacePrefix.count)), among: spaces) }

    /// What a Space's row says: how many windows and tabs it holds, and on which displays (the ones its windows are meant for: a hidden window may report none).
    func spaceLine(_ space: Space) -> String {
        let own = windows(in: space.id)
        let held = tabCount(in: space.id)
        var displays: [String] = []
        for name in own.compactMap({ $0.wanted.displayName }) where !displays.contains(name) { displays.append(name) }
        let parts = ["\(own.count) window\(own.count == 1 ? "" : "s")", "\(held) tab\(held == 1 ? "" : "s")"] + (displays.isEmpty ? [] : [displays.joined(separator: ", ")])
        return parts.joined(separator: " · ")
    }

    /// ↩: switches to the selected Space and closes the launcher; on the current Space only closes it; on the New row makes that Space and switches to it.
    func runSpace() {
        let rows = spaceRows
        guard rows.indices.contains(commandSelection) else { return NSSound.beep() }
        switch rows[commandSelection] {
        case .space(let id) where id == currentSpaceID:
            if let over = overlaySurface { closeSearchOverlay(keying: over) } else { reset(); onDismiss() }
        case .space(let id):
            switchSpace(to: id)
            reset()
        case .new(let name):
            makeSpace(named: name)
            reset()
        }
    }

    /// ⇥: completes the text to `:` and the selected Space's name. Nothing on the New row, which has no name yet.
    func completeSpace() {
        let rows = spaceRows
        guard rows.indices.contains(commandSelection), case .space(let id) = rows[commandSelection], let space = spaces.first(where: { $0.id == id }) else { return }
        // A name the list would not take as a query (saved before names were checked) stays in the full list, switchable, and is not completed.
        guard let completed = Spaces.completion(of: space) else { return NSSound.beep() }
        query = completed
    }

    /// Esc in the `:` list: the first press clears back to the plain prompt, the second closes (`escapeSearch`).
    func clearSpaceQuery() { query = "" }

    // MARK: Editing from the list (slice (b))

    static let spaceFooterHeight: CGFloat = 30

    /// The selected row's Space, nil on the New row.
    var selectedSpace: Space? {
        let rows = spaceRows
        guard rows.indices.contains(commandSelection), case .space(let id) = rows[commandSelection] else { return nil }
        return spaces.first { $0.id == id }
    }

    /// Every tab in a Space's windows, hidden runs included.
    func tabCount(in space: UUID) -> Int {
        let ids = Set(windows(in: space).compactMap(\.id))
        return tabs.filter { $0.windowID.map(ids.contains) ?? false }.count
    }

    /// The window the launcher was asked from, nil when that is the stage (no window) or none.
    var windowAskedFrom: TabSurface? {
        (overlaySurface ?? searchTarget).flatMap { $0.isStage ? nil : $0 }
    }

    func moveRefusal(into space: Space) -> String? {
        let window = windowAskedFrom
        let pendingNew = window.map { WindowTabs.isPendingNew(made: $0.isNew, tabs: tabs(in: $0).count) } ?? false
        return Spaces.moveRefusal(windowSpace: window?.space, pendingNew: pendingNew, to: space.id)
    }

    /// ⌃R: the selected Space's name becomes a field in its row. ↩ saves (`commitSpaceRename`), esc cancels.
    func beginSpaceRename() {
        guard let space = selectedSpace else { return NSSound.beep() }
        spaceNote = nil
        spaceRenameText = space.name
        renamingSpace = space.id
    }

    /// A Space's row of the board's list dragged onto another's (`Spaces.moving`): the Spaces' order changes, and with it the ⌃⌥ digits, ⌘[ and ⌘] and the `:` list. Windows, tabs and the
    /// current Space stay as they are. Saved at once.
    func moveSpace(_ id: UUID, onto target: UUID) {
        let moved = Spaces.moving(id, onto: target, among: spaces)
        guard moved != spaces else { return }
        spaces = moved
        saveSessions()
    }

    /// ↩ in the field: saves the name, or says on the row why not and leaves the field up.
    func commitSpaceRename() {
        guard let id = renamingSpace else { return }
        switch Spaces.rename(id, to: spaceRenameText, among: spaces) {
        case .refused(let why):
            spaceNote = why
            NSSound.beep()
        case .ok(let name):
            if let at = spaces.firstIndex(where: { $0.id == id }) { spaces[at].name = name }
            saveSessions()
            endSpaceRename()
            clampSpaceSelection()
        }
    }

    /// Ends the field, saving nothing, and gives the keyboard back to the search.
    func endSpaceRename(refocusing: Bool = true) {
        guard renamingSpace != nil else { return }
        renamingSpace = nil
        spaceRenameText = ""
        spaceNote = nil
        if refocusing { focusToken += 1 }
    }

    // MARK: A Space with no window goes (2026-12-09)

    /// The one place a Space is deleted: after a window left `space` (`closeWindow`) or a switch did (`switchSpace`, so also a move's), it goes if no window is in it and it is not the last
    /// (`Spaces.pruning`). Only that Space is looked at, never the one entered, which a new Space has no window in yet. The current Space going switches first, as any switch does. True when it
    /// switched, so the caller has nothing to show.
    @discardableResult
    func removeEmptySpace(leftBy space: UUID?) -> Bool {
        guard let space else { return false }
        let pruned = Spaces.pruning(spaces, current: currentSpaceID, occupied: Set(windowSurfaces.compactMap(\.space)), considering: [space])
        guard !pruned.removed.isEmpty else { return false }
        let switching = pruned.current != currentSpaceID
        if switching { switchSpace(to: pruned.current, pruningTheOneLeft: false) }
        for id in pruned.removed { keyedInSpace[id] = nil }
        spaces = pruned.spaces
        saveSessions()
        return switching
    }

    /// ⇧↩: the window the launcher was asked from, with all its tabs, goes into the selected Space and the keyboard follows it. The Space left keeps its keyboard on its frontmost window, or goes
    /// when that was its only window (the switch deletes it, `removeEmptySpace`).
    func moveWindowHere() {
        guard let space = selectedSpace else { return NSSound.beep() }
        if let why = moveRefusal(into: space) {
            spaceNote = why
            return NSSound.beep()
        }
        guard let window = windowAskedFrom else { return }
        let leaving = currentSpaceID
        let order = NSApp.orderedWindows
        let heir = windows(in: leaving).filter { $0 !== window }
            .compactMap { surface in surface.window.map { (surface, order.firstIndex(of: $0) ?? Int.max) } }
            .min { $0.1 < $1.1 }?.0
        window.space = space.id
        switchSpace(to: space.id, keying: window)
        keyedInSpace[leaving] = heir
        reset()
    }

    private func clampSpaceSelection() { commandSelection = min(commandSelection, max(spaceRows.count - 1, 0)) }

    // MARK: The board's list of Spaces and windows (2026-12-13)

    /// Every tab window with its Space and the display it is meant for, in the order they were made: the rows the session board's list draws under each Space, and what a drop on it resolves.
    var boardWindows: [BoardSpaces.Window] {
        windowSurfaces.compactMap { surface in
            guard let id = surface.id, let space = surface.space else { return nil }
            return BoardSpaces.Window(id: id, space: space, display: surface.wanted.displayName ?? surface.window?.screen?.localizedName)
        }
    }

    /// The window of a Space's row that last had the keyboard there, which a card dropped on the Space goes to (`BoardSpaces.drop`); nil for any other row.
    func keyedWindow(in row: BoardSpaces.Filter) -> UUID? {
        guard case .space(let id) = row else { return nil }
        return keyedInSpace[id]?.id
    }

    /// A card dropped on the board's list: the tab goes where `drop` says, by `move(_:to:showing:)`, the move the strip's drag and the move picker make. A Space with no window gets one on the
    /// display of the window the board is over (`Spaces.displayForNewSpace`). Nothing is shown or brought forward: the board stays up and the keyboard where it was. False when the tab is gone
    /// or no display can hold a new window.
    func moveTabFromBoard(_ id: UUID, _ drop: BoardSpaces.Drop) -> Bool {
        guard let tab = tabs.first(where: { $0.id == id }) else { return false }
        CursorTrace.grip("board drop moves a tab \(CursorTrace.focusFields())")
        switch drop {
        case .move(let window):
            guard let target = windowSurfaces.first(where: { $0.id == window }) else { return false }
            move(tab, to: target, showing: false)
        case .moveToNewWindow(let space):
            let asked = overlaySurface.flatMap { displayID(of: $0) }
            guard let display = Spaces.displayForNewSpace(askedFrom: asked, key: displayID(of: keySurface), among: Self.currentDisplays()) else { return false }
            move(tab, to: openWindow(on: display, in: space, quietly: true), showing: false)
        case .nothing, .refuse:
            return false
        }
        return true
    }

    // MARK: Panel access

    /// The name of the Space that holds the tab a plain `find_open` would bring up, when it is not the one on screen: the conversation's open pane, or the tab the row names.
    func otherSpaceName(holding result: SearchResult) -> String? {
        let tab = result.tab.flatMap { ref in tabs.first { $0.matches(ref) } }
            ?? tabs.first { $0.sessions.contains { $0.isClaude && $0.record.conversationID == result.sessionID } }
        return tab.flatMap(otherSpaceName(of:))
    }
}

/// A Space's row in the `:` list: its name, what it holds, and a mark when it is the one on screen.
struct SpaceRow: View {
    let space: Space
    let line: String
    let current: Bool
    let selected: Bool
    /// The name being typed when ⌃R made the row a field; ↩ calls `save` and esc `cancel`.
    var renaming: Binding<String>?
    var save: () -> Void = {}
    var cancel: () -> Void = {}
    @FocusState private var typing: Bool

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: "transcript", symbol: "rectangle.3.group")
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    if let renaming {
                        TextField("Name", text: renaming)
                            .textFieldStyle(.plain)
                            .font(.system(size: 13, weight: .medium))
                            .focused($typing)
                            .onSubmit(save)
                            .onKeyPress(.escape) { cancel(); return .handled }
                            .onAppear { DispatchQueue.main.async { typing = true } }
                    } else {
                        Text(space.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    }
                    if current { WordBadge(text: "current") }
                }
                Text(line).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.spaceRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }
}

/// The last row of the `:` list: a Space that does not exist yet, named what was typed.
struct NewSpaceRow: View {
    let name: String
    let selected: Bool

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: "transcript", symbol: "plus.rectangle.on.rectangle")
            VStack(alignment: .leading, spacing: 1) {
                Text("New Space ‘\(name)’").font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text("Starts with one blank window").font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.spaceRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }
}
