import AppKit
import SwiftUI
import VarnickPeer

// Spaces (option 06 of `tabs-tied-to-one-window`, slice (a)): several named sets of tab windows, one on screen. A switch orders one Space's windows out and another's in, and every session
// runs on. The panel is in no Space and shows over every one until slice (d). The rules that need no window are `Spaces` in VarnickPeer (checked by `make check-windows`); this orders
// windows, keys them and draws. Where-it-breaks.md, Windows, has what a change here must keep.

extension LauncherModel {
    // MARK: What there is

    var currentSpace: Space { spaces.first { $0.id == currentSpaceID } ?? spaces[0] }

    /// The tab windows of a Space, in creation order (the ⌘` order).
    func windows(in space: UUID?) -> [TabSurface] { windowSurfaces.filter { $0.space == space } }
    var currentSpaceWindows: [TabSurface] { windows(in: currentSpaceID) }

    func spaceName(of surface: TabSurface) -> String { spaces.first { $0.id == surface.space }?.name ?? currentSpace.name }

    /// The panel is in every Space (through slice (c)); a tab window is in its own.
    func isInCurrentSpace(_ surface: TabSurface) -> Bool { surface.isPanel || surface.space == currentSpaceID }

    /// The name of the Space `tab` lives on when it is not the one on screen: what a session's `show` and `find_open` refuse with, since no tool switches Space.
    func otherSpaceName(of tab: ClaudeTab) -> String? {
        let home = surface(of: tab)
        return isInCurrentSpace(home) ? nil : spaceName(of: home)
    }

    static func otherSpaceRefusal(_ name: String) -> String { "That tab is on the Space \(name), which isn't showing: ask the user" }

    // MARK: Switching

    /// Switches to Space `id`, with Varnick shown on it. As hiding does, it first closes the launcher's overlay (a window ⌘⇧N made with nothing in it goes with it), any picker and any
    /// tab drag. It orders out the windows of the other Spaces and in those of this one, then gives the keyboard to `keying` if given, else to the window last keyed there, else its first
    /// window, else the panel (`Spaces.switching`). Nothing ends: a hidden Space's sessions run on and raise their notices, since a window that is ordered out is never key.
    /// With Varnick hidden only the Space changes, and the show that follows (this one's) brings its windows.
    func switchSpace(to id: UUID, keying requested: TabSurface? = nil) {
        guard id != currentSpaceID, spaces.contains(where: { $0.id == id }) else { return }
        let up = SessionBoard.panelIsVisible
        tabDrag.cancel()
        closeSearchOverlay()
        pendingSplit = nil
        pendingMove = nil
        for each in surfaces { each.strip.closeList() }
        let leaving = currentSpaceID
        let keyedHere = lastKeyed
        let located = windowSurfaces.compactMap { surface -> (id: UUID, space: UUID)? in
            guard let window = surface.id, let space = surface.space else { return nil }
            return (window, space)
        }
        let there = keyedInSpace[id].map { $0.id.map { Spaces.Place.window($0) } ?? .panel }
        let plan = Spaces.switching(to: id, windows: located, lastKeyed: there)
        if up { for window in plan.out { windowSurfaces.first { $0.id == window }?.window?.orderOut(nil) } }
        // AppKit hands the keyboard on as a window goes (to the panel, which stays up): the window it was in is where a switch back gives it.
        keyedInSpace[leaving] = keyedHere
        currentSpaceID = id
        // Their display may have gone or come back while they were out: they show where the rule puts them now.
        replaceWindows()
        var target = requested
        if target == nil {
            if case .window(let window)? = plan.keyboard { target = windowSurfaces.first { $0.id == window } } else { target = panelSurface }
        }
        keyedInSpace[id] = target
        saveSessions()
        if up {
            for window in plan.in where window != target?.id { windowSurfaces.first { $0.id == window }?.window?.orderFrontRegardless() }
        }
        showSpace(target ?? panelSurface, false)
    }

    /// `activate`'s switch: a tab to be shown in a window of another Space switches there first. Nothing else switches Space for a tab (a session's `show` refuses instead).
    func switchSpace(toShow surface: TabSurface) {
        if let space = surface.space, space != currentSpaceID { switchSpace(to: space, keying: surface) }
    }

    /// A new Space named `typed` (the launcher's `:`) or, with none, "Space n" (the menu): made and switched to at once, with one blank window filling the display of the window the
    /// launcher was asked from, else the key window's, else the main display, with the keyboard. False when the name is another Space's.
    @discardableResult
    func makeSpace(named typed: String?) -> Bool {
        let typedName = typed.map(Spaces.normalized) ?? ""
        let name = typedName.isEmpty ? Spaces.nextName(among: spaces) : typedName
        guard !Spaces.isTaken(name, among: spaces) else {
            NSSound.beep()
            return false
        }
        // Read before the launcher's overlay closes with the switch.
        let up = SessionBoard.panelIsVisible
        let asked = (overlaySurface ?? searchTarget).flatMap { displayID(of: $0) }
        let key = up ? displayID(of: keySurface) : nil
        let display = Spaces.displayForNewSpace(askedFrom: asked, key: key, among: Self.currentDisplays())
        let space = Space(id: UUID(), name: name)
        spaces.append(space)
        switchSpace(to: space.id)
        if let display {
            showSpace(openWindow(on: display), false)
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
        let ids = Set(own.compactMap(\.id))
        let held = tabs.filter { tab in !tab.isHiddenRun && (tab.windowID.map(ids.contains) ?? false) }.count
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
        query = Spaces.completion(of: space)
    }

    /// Esc in the `:` list: the first press clears back to the plain prompt, the second closes (`escapeSearch`).
    func clearSpaceQuery() { query = "" }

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

    var body: some View {
        HStack(spacing: 12) {
            SourceTile(source: "transcript", symbol: "rectangle.3.group")
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(space.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                    if current { WordBadge(text: "current") }
                }
                Text(line).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if selected { KeyHint(label: current ? "Close" : "Switch", keys: ["↩"]).font(.system(size: 11)) }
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
            if selected { KeyHint(label: "Make", keys: ["↩"]).font(.system(size: 11)) }
        }
        .padding(.horizontal, 10)
        .frame(height: LauncherModel.spaceRowHeight)
        .background(selected ? Theme.selection : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .padding(.horizontal, 6)
        .contentShape(Rectangle())
    }
}
