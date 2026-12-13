import Carbon
import Combine
import VarnickPeer
import SwiftUI

// Split picker (⌘⇧E / ⌘⇧O).
extension LauncherModel {
    /// Reads the custom apps from disk each time, for the focused pane's project.
    func askSplit(_ axis: SplitAxis) {
        guard showsTerminal, let tab = activeTab else { return }
        keySurface.strip.closeList()
        pendingMove = nil
        let focused = tab.focused
        if let reason = layoutLockReason(of: tab) { return focused.showRefusal(reason) }
        if let host = tab.host {
            // Another machine's tab splits there, for the machine in control of it: Claude, a terminal, a page, and the apps that machine lists.
            pickerItems = PickerItem.items(hostApps: [])
            askHostApps(host, folder: focused.record.directory, tab: tab)
        } else {
            pickerItems = PickerItem.items(apps: CustomApp.available(from: focused.record.directory))
        }
        pickerSelection = pickerItems.firstIndex { $0.kind == .terminal } ?? 0
        pickerSurface = keySurface
        pendingSplit = axis
    }

    /// Asks the host of a tab for the apps it can run, and adds their tiles when the picker is still up for that tab. A host that doesn't answer, or
    /// runs none (a headless one), leaves the built-ins.
    private func askHostApps(_ host: String, folder: String, tab: ClaudeTab) {
        pickerAppsTask?.cancel()
        var request = PeerRequest(.apps)
        request.folder = folder
        pickerAppsTask = Task { [weak self] in
            guard case .success(let reply) = await PeerManager.shared.send(request, to: host, timeout: 8), !Task.isCancelled, let self,
                  self.pendingSplit != nil, self.activeTab === tab else { return }
            self.pickerItems = PickerItem.items(hostApps: reply.apps ?? [])
            self.pickerSelection = min(self.pickerSelection, self.pickerItems.count - 1)
        }
    }

    /// Esc over the address of a page: back to the tiles.
    func cancelAddress() {
        pickerAsksAddress = false
        pickerAddress = ""
    }

    /// Keys while the picker is up: a tile's key picks it, arrows move, ↩ picks, esc cancels.
    func pickerKey(_ event: NSEvent) {
        let items = pickerItems
        switch Int(event.keyCode) {
        case kVK_Escape: finishSplit(nil)
        case kVK_Return, kVK_ANSI_KeypadEnter: finishSplit(items[pickerSelection].kind)
        case kVK_LeftArrow: pickerSelection = PickerItem.move(from: pickerSelection, count: items.count, .left)
        case kVK_UpArrow: pickerSelection = PickerItem.move(from: pickerSelection, count: items.count, .up)
        case kVK_DownArrow: pickerSelection = PickerItem.move(from: pickerSelection, count: items.count, .down)
        case kVK_RightArrow, kVK_Tab: pickerSelection = PickerItem.move(from: pickerSelection, count: items.count, .right)
        default:
            // A letter picks a tile only on its own (or with ⇧ or ⌥): ⌘⇧E / ⌘⇧O, which open the picker, must not pick a custom app whose key is e or o.
            let key = event.modifierFlags.isDisjoint(with: [.command, .control]) ? event.charactersIgnoringModifiers?.lowercased() ?? "" : ""
            if !key.isEmpty, let item = items.first(where: { $0.key == key }) { finishSplit(item.kind) } else { NSSound.beep() }
        }
    }

    func finishSplit(_ kind: PaneKind?, address: String? = nil) {
        guard let axis = pendingSplit else { return }
        // A page in a tab of another machine needs its address before it can open there.
        if kind == .web, address == nil, activeTab?.host != nil {
            pickerAsksAddress = true
            return
        }
        pendingSplit = nil
        if let kind {
            split(axis, kind: kind, address: address)
        } else if let tab = activeTab {
            tab.focus(tab.focused)
        }
    }
}
