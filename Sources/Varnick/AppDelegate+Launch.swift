import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

// The launch: what the app starts, and the Edit menu.
extension AppDelegate {
    func applicationDidFinishLaunching(_ note: Notification) {
        // First, before anything can run the run loop: the gate's count of runs must start here, since zebkit traps if it starts inside one.
        RunLoopGate.install()
        Self.onTerminate()
        // Before `storeSkipPermissionsIfAbsent`, whose key is one of the two things that tell an earlier install (`FirstRun.welcomeAtLaunch`).
        Settings.storeWelcomeAtLaunch()
        Settings.storeSkipPermissionsIfAbsent()
        Settings.storeTextGenerationIfAbsent()
        Settings.storeKeepSessionsOn()
        makeModel(atLaunch: true)
        spoken = SpokenRequests(model: model)
        // Claude Code's login shell is read once per launch, off the main thread, so a first request doesn't wait for it. With Hey
        // Varnick on, its local check runs too: nothing is sent, and the first request finds it done.
        if Settings.shared.activeTextGeneration.runOn == .claude {
            if Settings.shared.heyVarnick { Task { await claudeCode.checkLogin() } } else { claudeCode.prepare() }
        }
        // What turns on the ending of what ended panes left running (`Zmx.endLeftovers`), and its one fact from AppKit: an app with a Dock
        // icon is something the user sees and can quit, so the tree it is in is never ended as a leftover. Read off the main thread too:
        // `NSRunningApplication` answers from any thread.
        Zmx.showsAsApp = { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }
        model.cleanUpAfterLastRun()
        // Catalog apps whose release changed, once the saved tabs say how many panes run each (for the log line only: a swap goes under
        // open panes, so tabs that didn't load don't hold it back). Always called: a pane starting an app fresh waits on its gate.
        AppCatalog.refreshAtLaunch(panes: model.openAppPanes())
        PeerManager.shared.model = model
        PeerManager.shared.onRemoved = { [weak self] in Task { await self?.syncHistory() } }
        PeerManager.shared.start()
        SharedPages.shared.start(model: model)
        // After the peer link is refreshed: the server's first request is a hello through it.
        PhonePageServer.shared.apply()
        model.onDismiss = { [weak self] in self?.hide() }
        // The tab windows are one Space: shown and hidden together. A window brought forward (a tab shown in it) shows the Space if it was hidden; one already up only changes who
        // has the keyboard.
        model.showSpace = { [weak self] surface in
            guard let self else { return }
            if VarnickShown.isUp { self.bringToFront(keying: surface, spaceWasUp: true) } else { self.show(keying: surface) }
        }
        model.askUpdateRestart = { [weak self] in self?.askUpdateRestart() }
        model.watchKeyWindow()
        model.presentOverlay = { [weak self] surface in self?.presentOverlay(over: surface) }
        model.dismissOverlay = { [weak self] surface in self?.dismissOverlay(keying: surface) }

        sizeSub = model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in self?.resizeOverlay() }

        // A click in a split pane (terminal, page or file) focuses that pane.
        // Every tab window is a window of Varnick's: each event acts on the window it came in (`LauncherModel.surface(for:)`).
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            // A click says where the typing goes from here (`swallowsStrayTyping`).
            self?.model.choseWhereToType()
            guard let self, let surface = self.model.surface(for: event.window) else { return event }
            // The hidden tabs' list closes on a click outside it; the click goes on.
            surface.strip.mouseDown(event)
            guard var view = event.window?.contentView?.hitTest(event.locationInWindow) else { return event }
            // A file pane's rendered Markdown is a web view inside its FileViewer, which the walk up finds.
            while !(view is LocalProcessTerminalView || view is FileViewer || view is ChromiumPage),
                  let up = view.superview { view = up }
            self.model.focusPane(showing: view, in: surface)
            return event
        }

        // A split's divider takes the pointer within a zone around it, before the pane under it does (`DividerGrab`).
        NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self, self.model.surface(for: event.window) != nil else { return event }
            // Under the overlay a divider's zone takes nothing (`SearchOverlayWindow.shields` drops the same moves in `sendEvent`; monitor order against it is undocumented).
            if SearchOverlayWindow.shields(event) { return nil }
            return self.model.grabDivider(event)
        }

        // Shortcuts (Settings › Shortcuts), caught before the terminal view swallows them.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // ⌘W and Done held down act once: a pane, and its tab, go at once, so each repeat would end the next one.
            if event.isARepeat, let held = Settings.shared.action(for: event), held == .endPane || held == .doneSession { return nil }
            if self.model.swallowsStrayTyping(event) { return nil }
            self.model.noteTyped(event)
            guard let surface = self.model.surface(for: event.window) else {
                // The launcher's overlay is no surface: it takes none of the shortcuts that act on the tab beneath it. The one that brought it up only keeps it up.
                guard event.window is SearchOverlayWindow else { return event }
                // Typing in it is typing in Varnick to Panel access (`refuseWhileBusy`).
                PanelAccess.shared.noteKey(event)
                // A shortcut being recorded (Settings › Shortcuts) takes every key, here as in a window.
                if Settings.shared.recording != nil {
                    Settings.shared.record(event)
                    return nil
                }
                // The Restart Varnick card and the Quit card take every key. A card overlay with no card asked is empty: it closes.
                if Overlays.isEmptyCard(self.model.overlayContent.rule, restartAsked: self.model.askingRestart, quitAsked: self.model.askingQuit) {
                    self.model.closeSearchOverlay(keying: self.model.overlaySurface)
                    return nil
                }
                if self.model.answerRestartKey(event) { return nil }
                if self.model.answerQuitKey(event) { return nil }
                let mods = event.modifierFlags.intersection(KeyCombo.relevant)
                // Esc closes Settings; the Settings › Resources tab, when it shows, takes the rest of its keys first (the tab underneath gets none of them).
                if self.model.showingSettings, Int(event.keyCode) == kVK_Escape, mods.isEmpty {
                    self.model.toggleSettings()
                    return nil
                }
                if self.model.settingsResources.isShown, self.model.settingsResources.key(event) { return nil }
                // Resources' keys, the End session key included (⌘W closes the selected tab and reaches nothing else).
                if self.model.showingResources, self.model.resources.key(event) { return nil }
                // The board's own keys (its navigation, Tab, esc, D, R and the End session key) first.
                if self.model.overlayBoard, self.model.board.key(event) { return nil }
                // ↑ and ↓ in the launcher move its selection here, before the search field sees them (`LauncherKeys`): through the field's own handlers alone a state in which the field
                // kept the arrow for itself left every list unselectable while typing still worked.
                if self.model.overlayLauncher,
                   let step = LauncherKeys.step(keyCode: Int(event.keyCode), hasModifiers: !event.modifierFlags.intersection(KeyCombo.relevant).isEmpty,
                                                composing: (event.window?.firstResponder as? NSTextView)?.hasMarkedText() == true, renaming: self.model.renamingSpace != nil) {
                    self.model.move(step)
                    return nil
                }
                // ⌘` and ⌘⇧` do nothing there either: the overlay is closed (esc, or a click) before the keyboard moves to another window.
                guard let action = Settings.shared.action(for: event) else { return event }
                switch action {
                case .backToSearch:
                    // ⌘N over the board, Settings or Resources swaps it for the launcher; over the launcher it only keeps it up.
                    if !self.model.overlayLauncher, let over = self.model.overlaySurface { self.model.askForNewTab(in: over) } else { self.model.focusToken += 1 }
                    return nil
                // A terminal tab from the launcher lands in the window it is over, as a session started there does: with no tab open it is the direct way to a plain shell.
                case .newTerminalTab where self.model.overlayLauncher:
                    self.model.newTerminalTab()
                    return nil
                case .sessionBoard:
                    if let over = self.model.overlaySurface { self.model.toggleBoard(from: over) }
                    return nil
                // Settings and Resources open over the same window, from any overlay but a card (which took every key above).
                case .settings:
                    if let over = self.model.overlaySurface { self.model.toggleSettings(from: over) }
                    return nil
                case .resources:
                    if let over = self.model.overlaySurface { self.model.toggleResources(from: over) }
                    return nil
                // ⌘W in Settings closes it, as esc does: it ends nothing, and reaches no tab beneath. (Settings' Resources tab, showing, took it above.)
                case .endPane where self.model.showingSettings:
                    self.model.toggleSettings()
                    return nil
                case .nextWindow, .previousWindow: return nil
                // From an overlay a switch closes it, as ⌃⌥ a digit does.
                case .previousSpace, .nextSpace: return self.stepSpace(action == .nextSpace ? 1 : -1) ? nil : event
                default: return event
                }
            }
            // Only the time of the key, so a session's `show` (Panel access) leaves the user typing here alone; what is returned for any key is unchanged.
            // A key a session's `keys` posted is told by its stamp and does not count.
            PanelAccess.shared.noteKey(event)
            let settings = Settings.shared
            if settings.recording != nil {
                settings.record(event)
                return nil
            }
            // A card takes keys only in its own overlay (above): a window of Varnick's typed into while one waits is typed into as usual.
            // Esc cancels a pane being dragged by its grip (`PaneDrag`).
            if self.model.cancelPaneDrag(event) { return nil }
            // And a tab being dragged out of its strip (`TabDrag`).
            if self.model.cancelTabDrag(event) { return nil }
            // The move picker and the split picker take every key in the window they were asked in.
            if self.model.pendingMove != nil, self.model.pickerSurface === surface {
                self.model.moveKey(event)
                return nil
            }
            if self.model.pendingSplit != nil, self.model.pickerSurface === surface {
                // The address of a page for another machine's tab is typed into the picker's field: its keys go there.
                if self.model.pickerAsksAddress { return event }
                self.model.pickerKey(event)
                return nil
            }
            // The hidden tabs' list takes ↑ ↓ ↩ and esc while it is open: the pane under it gets none of them.
            if self.model.showsTabs(on: surface), surface.strip.key(event) { return nil }
            // A pane asking whether to end or restart its working session takes esc and ↩ first: they must not reach Claude.
            if self.model.answerPaneQuestion(event) { return nil }
            // A key no shortcut takes may be the Edit menu's, which a Chromium page would keep from it.
            guard let action = settings.action(for: event), self.perform(action, in: surface) else {
                surface.shown?.focused.typedInto = true
                return ChromiumPage.giveMenuKey(event) ? nil : event
            }
            return nil
        }

        NSApp.mainMenu = Self.editMenu()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = FoldMark.menuBarImage(.off)
        // A bare executable has no bundle icon; AppKit shows this wherever it shows the app's icon.
        NSApp.applicationIconImage = FoldMark.appIcon()
        let menu = NSMenu()
        menu.autoenablesItems = false   // the listening item is disabled below macOS 26
        // Above everything, hidden until a scheduled check finds an update while the person is elsewhere, or one waits for the next quit (`UpdateReminder`).
        updateLineItem = menu.addItem(withTitle: "Update available", action: #selector(updateLineChosen), keyEquivalent: "")
        updateLineItem.target = self
        updateLineItem.isHidden = true
        updateLineSeparator = NSMenuItem.separator()
        updateLineSeparator.isHidden = true
        menu.addItem(updateLineSeparator)
        showItem = menu.addItem(withTitle: "Show Varnick", action: #selector(showFromMenu), keyEquivalent: "")
        menu.addItem(.separator())
        listenItem = menu.addItem(withTitle: "Start Listening", action: #selector(toggleListening), keyEquivalent: "")
        recordItem = menu.addItem(withTitle: "Record Call…", action: #selector(toggleRecording), keyEquivalent: "")
        voiceItem = menu.addItem(withTitle: "Start Voice mode", action: #selector(toggleVoiceMode), keyEquivalent: "")
        menu.addItem(withTitle: "Show Transcript", action: #selector(showTranscript), keyEquivalent: "")
        menu.addItem(.separator())
        // Varnick has no menu bar of its own (an accessory app), so the help is here: the welcome card, brought back.
        menu.addItem(withTitle: "Welcome to Varnick", action: #selector(showWelcomeFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Report a Problem…", action: #selector(reportProblemFromMenu), keyEquivalent: "")
        updatesItem = menu.addItem(withTitle: "Check for Updates…", action: #selector(checkForUpdatesFromMenu), keyEquivalent: "")
        restartItem = menu.addItem(withTitle: "Restart Varnick", action: #selector(restartFromMenu), keyEquivalent: "")
        menu.delegate = self
        menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        if let button = statusItem.button {
            noticeDot.isHidden = true
            noticeDot.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(noticeDot)
            NSLayoutConstraint.activate([
                noticeDot.widthAnchor.constraint(equalToConstant: NoticeDot.diameter),
                noticeDot.heightAnchor.constraint(equalToConstant: NoticeDot.diameter),
                noticeDot.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -2),
                noticeDot.topAnchor.constraint(equalTo: button.topAnchor, constant: 2),
            ])
        }
        model.notifier.start(model: model)
        // The saved tabs are restored and the notifier reads by now. The first check runs a slot missed while Varnick was quit, once.
        model.startAutomations()
        // The watches sessions asked Varnick to keep (ADR 0054): after the saved tabs are restored, so a watch's pane is found where it was.
        WatchManager.shared.start(model: model)
        // Last: the updater's first check, or its question at the second launch, comes with Varnick settled. Only in an installed app (ADR 0052).
        Updates.shared.onReminderChange = { [weak self] in self?.showUpdateLine() }
        Updates.shared.start()
        model.startVoiceSession()
        ScreenRecorder.shared.onNotice = { [weak self] line in self?.model.notifier.raiseRecordingNotice(line) }
        // A recording cut off by the last quit may never have been marked as left out of Time Machine.
        Task.detached(priority: .utility) { ScreenRecordings.markUnexcluded() }
        MessagesSetup.shared.start(model: model, claudeCode: claudeCode)
        PresenceReader.shared.start()

        settingsSubs = [
            model.notifier.$notices
                .sink { [weak self] notices in self?.showNotices(notices) },
            // The global hotkeys follow their bindings, and are off while recording so the
            // current one can be pressed (and rebound) without hiding the panel.
            Settings.shared.$overrides.combineLatest(Settings.shared.$recording)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.registerHotKey() },
            // One key for each Space that exists, registered again when one is made or deleted. After the publisher has sent: the new list is read.
            model.$spaces.dropFirst()
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.registerSpaceHotKeys() },
            Settings.shared.$fontSize
                .sink { [weak self] size in self?.model.applyFontSize(size) },
            // Turning Screen access off ends the sessions' tools at once, with no restart: each call reads the switch.
            Settings.shared.$screenAccess.dropFirst().removeDuplicates()
                .sink { on in if !on { ScreenAccess.shared.switchedOff() } },
            Listener.shared.$state
                .sink { [weak self] state in self?.showListening(state) },
            // Read after the change (a publisher sends before it), since the menu and the icon read the recorder's own state.
            ScreenRecorder.shared.$state
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.showRecording() },
            // The phone page's server follows its setting; `apply` reads the setting itself, once didSet has run.
            Settings.shared.$servePhonePage.dropFirst().removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { _ in PhonePageServer.shared.apply(settingChanged: true) },
        ]
        // Voice mode's icon and menu item follow its state; the menu item also follows Hey Varnick's and the voice session's switches.
        if let spoken {
            settingsSubs.append(spoken.$look.sink { [weak self] look in self?.showVoiceMode(look) })
            settingsSubs.append(Settings.shared.$heyVarnick.combineLatest(Settings.shared.$ownStepsOn)
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.showVoiceItem() })
        }
        startHistorySync()

        // The tab windows saved at the last quit, each on its display or waiting on the main one. Before the panel shows, so the keyboard ends in the panel.
        model.openRestoredWindows()
        show()
        // A banner's click that launched Varnick, held until the model and the restored tabs exist.
        if let waiting = pendingBannerPane {
            pendingBannerPane = nil
            openBannerPane(waiting)
        }
        // Last, so nothing of the launch waits on it: the offer to report a crash the last run left (`ProblemReporting`), asked once.
        ProblemReporting.offerLastCrash()
    }

    /// No menu bar shows (accessory app), but key equivalents still go through the main
    /// menu: without an Edit menu, ⌘C / ⌘V / ⌘A do nothing in web panes and text fields.
    private static func editMenu() -> NSMenu {
        let main = NSMenu()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let item = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        item.submenu = edit
        main.addItem(item)
        return main
    }
}
