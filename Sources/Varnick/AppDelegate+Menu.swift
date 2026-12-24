import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// The status menu: its items, the notices and Spaces in it, and what they open.
extension AppDelegate {
    @objc func showFromMenu() { show() }

    /// The welcome card again, over the launcher (`LauncherModel.showWelcome`); the launcher is brought up as Show Varnick does.
    @objc func showWelcomeFromMenu() {
        // The card shows under an empty field, so a message waiting for the box (`unsentPrompts`) keeps to a later opening.
        let waiting = model.unsentPrompts
        model.unsentPrompts = []
        defer { model.unsentPrompts = waiting }
        model.showWelcome()
        show()
        // With a window open Show Varnick brings the window forward and not the launcher: the card is the launcher's, so it goes over the window that has the keyboard.
        if !model.overlayLauncher, !model.cardIsUp { model.openSearchOverlay(over: model.overlayAnchor) }
    }

    @objc func toggleListening() { Listener.shared.toggle() }

    @objc func toggleRecording() { ScreenRecorder.shared.toggle() }

    @objc func toggleVoiceMode() { spoken?.toggleVoiceMode(from: .menu) }

    /// Hidden when the restart can't work from here (`BuildUpgrade.menuRestartAvailable`), checked as the menu opens. The voice mode item is read
    /// again, and a call holding the microphone, read off the main actor, disables it while the menu is open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        restartItem.isHidden = !BuildUpgrade.menuRestartAvailable(database: model.store.path)
        updatesItem.isHidden = !Updates.shared.isRunning
        showNoticeItems(in: menu)
        showSpaceItems(in: menu)
        // The elapsed time and whether Screen Recording is granted are read as the menu opens.
        showRecording()
        showVoiceItem()
        callRead?.cancel()
        guard let spoken, !spoken.voiceModeActive, spoken.cannotStartVoiceMode == nil else { return }
        callRead = Task { [weak self] in
            guard !(await CallWatch.othersHoldingMicrophoneNow()).isEmpty, !Task.isCancelled, let self, !(self.spoken?.voiceModeActive ?? false) else { return }
            self.voiceItem.title += " (a call is using the microphone)"
            self.voiceItem.isEnabled = false
        }
    }

    /// The icon's dot follows the standing notices.
    func showNotices(_ notices: [SessionNotifier.Notice]) {
        standingNotices = notices
        showDot()
    }

    /// The icon's dot: on for a standing notice (orange when one is urgent) and, in the same quiet blue, for an update a scheduled check found while the person
    /// was elsewhere (`UpdateReminder.marksIcon`). VoiceOver hears both.
    private func showDot() {
        let notices = standingNotices
        let update = Updates.shared.reminder
        noticeDot.urgent = notices.contains { $0.kind.isUrgent }
        noticeDot.isHidden = notices.isEmpty && !update.marksIcon
        let spoken = [notices.isEmpty ? nil : notices.count == 1 ? "1 session needs a look" : "\(notices.count) sessions need a look", update.iconNote].compactMap { $0 }
        statusItem.button?.setAccessibilityValue(spoken.isEmpty ? nil : spoken.joined(separator: ", "))
    }

    /// The reminder changed: the menu's top line and the icon's dot follow it.
    func showUpdateLine() {
        let line = Updates.shared.reminder.line
        updateLineItem.title = line.map(UpdateReminder.title(of:)) ?? "Update available"
        updateLineItem.isHidden = line == nil
        updateLineSeparator.isHidden = line == nil
        showDot()
    }

    /// The line's choice: an update found while the person was elsewhere opens Sparkle's offer in front; a staged one opens Varnick's update question.
    @objc func updateLineChosen() {
        switch Updates.shared.reminder.line {
        case .available: Updates.shared.checkNow()
        case .restart: askUpdateRestart()
        case nil: break
        }
    }

    /// The notices above the usual items, newest first, as the menu opens.
    private func showNoticeItems(in menu: NSMenu) {
        for item in menu.items.reversed() where item.tag == Self.noticeItemTag { menu.removeItem(item) }
        let items = model.notifier.notices.compactMap { notice -> NSMenuItem? in
            guard let title = model.notifier.menuTitle(of: notice) else { return nil }
            let item = NSMenuItem(title: title, action: #selector(openNotice(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Self.noticeItemTag
            item.representedObject = notice.id
            return item
        }
        guard !items.isEmpty else { return }
        let clearAll = NSMenuItem(title: "Clear all", action: #selector(clearNotices), keyEquivalent: "")
        clearAll.target = self
        clearAll.tag = Self.noticeItemTag
        let separator = NSMenuItem.separator()
        separator.tag = Self.noticeItemTag
        for (index, item) in (items + [clearAll, separator]).enumerated() { menu.insertItem(item, at: index) }
    }

    /// The Spaces under Show Varnick, the current one checked, and New Space, as the menu opens.
    private func showSpaceItems(in menu: NSMenu) {
        for item in menu.items.reversed() where item.tag == Self.spaceItemTag { menu.removeItem(item) }
        guard let shown = menu.items.firstIndex(of: showItem) else { return }
        var items: [NSMenuItem] = []
        let rule = NSMenuItem.separator()
        rule.tag = Self.spaceItemTag
        items.append(rule)
        for (index, space) in model.spaces.enumerated() {
            let key = ShortcutAction.allCases.first { $0.spaceDigit == index + 1 }.flatMap { Settings.shared.combo($0) }
            let item = NSMenuItem(title: space.name + (key.map { " (\($0.label))" } ?? ""), action: #selector(spaceChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Self.spaceItemTag
            item.representedObject = space.id
            item.state = space.id == model.currentSpaceID ? .on : .off
            items.append(item)
        }
        let new = NSMenuItem(title: "New Space", action: #selector(newSpaceFromMenu), keyEquivalent: "")
        new.target = self
        new.tag = Self.spaceItemTag
        items.append(new)
        for (offset, item) in items.enumerated() { menu.insertItem(item, at: shown + 1 + offset) }
    }

    @objc func spaceChosen(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID else { return }
        goToSpace(id)
    }

    @objc func newSpaceFromMenu() { model.makeSpace(named: nil) }

    /// Clears every standing notice as choosing it would, without showing any pane or Settings.
    @objc func clearNotices() {
        model.notifier.clearAll()
    }

    /// Shows Varnick on the notice's pane, over the board or Settings if either is open.
    @objc func openNotice(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID else { return }
        openNotice(id: id)
    }

    /// A click on a macOS banner (`NoticeBanners`): the notice's own choice, with Varnick brought forward first as a click from another app needs. A pane or run that is gone since
    /// (or a banner an earlier run left) shows Varnick as it is.
    func openBannerPane(_ id: UUID?) {
        // A click that launched Varnick is delivered before the model is made (`makeModel`, in the launch): it waits for the end of the launch.
        switch NoticeBanner.click(pane: id, modelReady: model != nil, paneKnown: id.map { model?.claudePane($0) != nil || model?.endedRun($0) != nil } ?? false) {
        case .queue: pendingBannerPane = .some(id)
        case .openPane(let pane):
            NSApp.activate(ignoringOtherApps: true)
            openNotice(id: pane)
        case .showVarnick:
            NSApp.activate(ignoringOtherApps: true)
            if !VarnickShown.isUp { show() }
        }
    }

    private func openNotice(id: UUID) {
        // A paired Mac's ask to join messages between Macs (option 02 of `sessions-cant-reach-each-other-reliably`) opens Settings › Claude, where its checklist is. The
        // ask stays in Settings, with Dismiss, until this Mac is ready.
        if model.notifier.macAsks.contains(id) {
            model.notifier.clearMacAsks(from: id.uuidString.lowercased())
            showSettings(.claude)
            return
        }
        // A session's deletion of an automation opens Settings › Automations, where the list shows what is left.
        if model.notifier.deletions.contains(id) {
            model.notifier.clearDeletion(id)
            showSettings(.automations)
            return
        }
        // A watch whose session is gone opens Settings › Automations, where its Stop is. Choosing it clears the line; the watch goes on holding its events.
        if model.notifier.watchNotices.contains(id) {
            model.notifier.clearWatchNotice(id)
            showSettings(.automations)
            return
        }
        // A screen recording that stopped on its own: nothing to open, the line only goes.
        if model.notifier.recordingNotices.contains(id) {
            model.notifier.clearRecordingNotice(id)
            return
        }
        guard model.claudePane(id) != nil || model.endedRun(id) != nil else { return }
        if model.showingSettings { model.toggleSettings() }
        // A run whose process ended is resumed, as the Runs tab does.
        if model.claudePane(id) != nil { model.showPane(id) } else if let why = model.openRun(id) { model.claudeError = why }
        // The tab comes up in its window (`activate` brought it forward).
        if !VarnickShown.isUp { show() }
        model.notifier.clear(id)
    }

    /// Shows Settings on a section, from a notice: over the window that has the keyboard, else over the main display, Varnick shown first.
    private func showSettings(_ section: SettingsSection) {
        UserDefaults.standard.set(section.rawValue, forKey: "settingsSection")
        if !(VarnickShown.isUp && spaceHasKey) { show(keying: model.stageSurface, launcher: false) }
        if !model.showingSettings { model.toggleSettings() }
    }

    /// Nothing restarts until the card is confirmed. The card takes the Quit card's place when that shows.
    @objc func restartFromMenu() {
        if model.askingQuit {
            swapCards { model.answerQuit(.cancel) }
            beforeQuestion = nil
            cardCameFrom = nil
        }
        // Varnick up with the keyboard in a window keeps it there, and the card comes up over that window; else it is shown first, the card over the main display.
        if !(VarnickShown.isUp && spaceHasKey) { show(keying: model.stageSurface, launcher: false) }
        model.askRestart()
    }

    @objc func checkForUpdatesFromMenu() { Updates.shared.checkNow() }

    /// Opens the bug form on GitHub in the browser, prefilled with the version, macOS and Mac model (`ProblemReporting`); Varnick sends nothing.
    @objc func reportProblemFromMenu() { ProblemReporting.reportProblem() }

    @objc func showTranscript() {
        model.openTranscript()
        if !VarnickShown.isUp { show() }
    }
}
