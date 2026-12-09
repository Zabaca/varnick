import AppKit
import Carbon
import Combine
import VarnickPeer
import SwiftTerm
import SwiftUI

/// Borderless floating panel that can take keyboard focus without a Dock icon.
final class LauncherPanel: NSPanel {
    init(contentView: NSView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: LauncherModel.panelWidth, height: LauncherModel.searchHeight),
                   styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                   backing: .buffered, defer: false)
        self.contentView = contentView
        isFloatingPanel = true
        level = Self.floatingLevel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        // A split's divider reads the pointer in the event monitor (`DividerGrab`), which needs the moves.
        acceptsMouseMovedEvents = true
        // Off: it let the terminal view move the panel, eating mouse selection.
        // WindowDragArea drags from the chrome instead.
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        title = "Varnick"
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    /// Set while a page is being made (`stayingOpen`): the keyboard going to its window is not the person leaving, so the Quit card is not cancelled by it (`windowDidResignKey`).
    var keepOpen = false
    /// Floating, one level above the tab windows' (`.floating`), so a tab window never covers the panel.
    static let floatingLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
    /// Floating panels report AXSystemDialog, which window managers like Rectangle move
    /// but won't resize. Present as a standard window so they do both.
    override func accessibilitySubrole() -> NSAccessibility.Subrole? { .standardWindow }
    /// Runs `work` with `keepOpen` set, and gives the panel the keyboard back if `work` took it (making a Chromium page does: where-it-breaks, Chromium).
    /// Key is taken back only while Varnick is active: a panel made key would come in front of the app the user is in.
    func stayingOpen<T>(_ work: () -> T) -> T {
        let kept = keepOpen, wasKey = isKeyWindow
        keepOpen = true
        defer {
            if wasKey, !isKeyWindow, NSApp.isActive {
                NSLog("Varnick: the panel lost the keyboard while a page was made, and took it back")
                makeKey()
            }
            keepOpen = kept
        }
        return work()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    var panel: LauncherPanel!
    var model: LauncherModel!
    /// Hey Varnick: answers spoken requests heard by Listening.
    var spoken: SpokenRequests?
    var hotKey: HotKey?
    var listenHotKey: HotKey?
    var voiceHotKey: HotKey?
    var recordHotKey: HotKey?
    /// ⌃⌥1 to ⌃⌥9, one for each Space while two or more exist (`registerSpaceHotKeys`).
    private var spaceHotKeys: [HotKey] = []
    private static let toggleHotKeyID: UInt32 = 1
    private static let listenHotKeyID: UInt32 = 3
    private static let voiceHotKeyID: UInt32 = 4
    private static let recordHotKeyID: UInt32 = 5
    /// The Space keys' ids come after the four in use: this and the digit.
    private static let spaceHotKeyBase: UInt32 = 5
    var statusItem: NSStatusItem!
    private var listenItem: NSMenuItem!
    private var recordItem: NSMenuItem!
    private var voiceItem: NSMenuItem!
    /// What the menu bar icon is drawn from (`showIcon`): Listening running, the screen recorded, voice mode's look, and the pulse while Varnick works in voice mode.
    private var listeningNow = false
    private var recordingNow = false
    private var voiceLook = SpokenRequests.ModeLook.off
    private var pulse: Timer?
    private var pulseDimmed = false
    private static let pulseEvery: TimeInterval = 0.5
    /// The reading of whether a call holds the microphone, started as the menu opens (`menuNeedsUpdate`).
    private var callRead: Task<Void, Never>?
    private var showItem: NSMenuItem!
    private var restartItem: NSMenuItem!
    private var updatesItem: NSMenuItem!
    /// The menu's top line while an update is to be told of, and the line under it (`showUpdateLine`; `UpdateReminder`).
    private var updateLineItem: NSMenuItem!
    private var updateLineSeparator: NSMenuItem!
    /// The standing notices the icon's dot also follows (`showDot`).
    private var standingNotices: [SessionNotifier.Notice] = []
    /// The menu bar icon's dot while a notice stands (`SessionNotifier`), and the menu's items for them, found by this tag.
    private let noticeDot = NoticeDot()
    private static let noticeItemTag = 9001
    /// The menu's Spaces and its New Space item, rebuilt as the menu opens (`showSpaceItems`).
    private static let spaceItemTag = 9002
    var sizeSub: AnyCancellable?
    var settingsSubs: [AnyCancellable] = []
    let embedder = Embedder()
    let localReranker = LocalReranker()
    let textGenerator = TextGenerator()
    let embeddingServer = ModelServerState.forEmbeddings()
    let textGenerationServer = ModelServerState.forTextGeneration()
    let claudeCode = ClaudeCodeState()
    private var syncing = false
    private var syncAgain = false
    private var copying = false

    static var databasePath: String { DatabaseLocation.path(supportFolder: SupportFolder.url) }

    func makeModel() {
        DatabaseLocation.makeFolder(supportFolder: SupportFolder.url)
        let path = Self.databasePath
        let store: FavoritesStore
        do {
            try HistorySync.prepare(at: path)
            store = try FavoritesStore(path: path)
        } catch {
            fatalError("\(error.localizedDescription). Check VARNICK_DB.")
        }

        model = LauncherModel(store: store, embedder: embedder, localReranker: localReranker, textGenerator: textGenerator,
                              embeddingServer: embeddingServer, textGenerationServer: textGenerationServer, claudeCode: claudeCode)
    }

    /// Chrome history into the search database, now and every minute.
    private func startHistorySync() {
        Task { [weak self] in
            while let self {
                await self.syncHistory()
                try? await Task.sleep(for: .seconds(60))
            }
        }
        // Embed the archive as soon as the model finishes downloading, semantic search is turned on, Server is chosen, or
        // its address or model is submitted (a Check asked for in Settings).
        settingsSubs.append(embedder.$state.dropFirst().filter { $0 == .ready }
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
        settingsSubs.append(Settings.shared.$semanticSearch.dropFirst().filter { $0 }
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
        settingsSubs.append(Settings.shared.$searchEmbeddingsRunOn.dropFirst().filter { $0 == .server }
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
        settingsSubs.append(embeddingServer.userChecked
            .sink { [weak self] _ in Task { await self?.syncHistory() } })
    }

    /// A request while a sync runs (the model just downloaded, or semantic search was just turned on) runs once more after it.
    private func syncHistory() async {
        copyTranscripts()
        guard !syncing else { syncAgain = true; return }
        syncing = true
        defer { syncing = false }
        repeat {
            syncAgain = false
            await HistorySync.run(databasePath: model.store.path,
                                  embedder: { [embedder, embeddingServer] in await HistorySync.chosenEmbedder(embedder, server: embeddingServer) },
                                  pullingPeers: true, embedding: { Settings.shared.semanticSearch },
                                  summaries: model.textGeneration.summaryWriter())
            model.rebuildProjectIndex()
            model.applyWrittenTitles()
        } while syncAgain
    }

    /// The paired Macs' transcripts (`TranscriptCopies`), started with each history sync and not behind it: a sync that embeds for minutes must not hold them back.
    /// One pull at a time, so a request while one runs does nothing. A Mac removed here starts a sync at once, so its folder goes with its rows.
    private func copyTranscripts() {
        guard !copying else { return }
        copying = true
        Task {
            await TranscriptCopies.pull()
            copying = false
        }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        // First, before anything can run the run loop: the gate's count of runs must start here, since zebkit traps if it starts inside one.
        RunLoopGate.install()
        Self.onTerminate()
        Settings.storeSkipPermissionsIfAbsent()
        Settings.storeTextGenerationIfAbsent()
        Settings.storeKeepSessionsOn()
        PaneFolder.migrateOldScratchFolder()
        makeModel()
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
        // Catalog apps whose release changed, once the saved tabs say which apps panes run. Not when they didn't load: last run's
        // app servers may still be running in zmx with no restored pane to show for them, as the sweep above also assumes.
        if !model.savedStateFailed { AppCatalog.refreshAtLaunch(running: model.openAppFolders()) }
        PeerManager.shared.model = model
        PeerManager.shared.onRemoved = { [weak self] in Task { await self?.syncHistory() } }
        PeerManager.shared.start()
        // After the peer link is refreshed: the server's first request is a hello through it.
        PhonePageServer.shared.apply()
        model.onDismiss = { [weak self] in self?.hide() }
        // The panel and the tab windows are one Space: shown and hidden together. A window brought forward (a tab shown in it, a tab sent to the panel, a tab
        // window's search) shows the Space if it was hidden; one already up only changes who has the keyboard.
        model.showSpace = { [weak self] surface, forWindowSearch in
            guard let self else { return }
            if self.panel.isVisible { self.bringToFront(keying: forWindowSearch ? self.model.panelSurface : surface, spaceWasUp: true) } else { self.show(keying: surface, forWindowSearch: forWindowSearch) }
        }
        model.askUpdateRestart = { [weak self] in self?.askUpdateRestart() }
        model.watchKeyWindow()
        model.presentOverlay = { [weak self] surface in self?.presentOverlay(over: surface) }
        model.dismissOverlay = { [weak self] surface in self?.dismissOverlay(keying: surface) }

        let host = NSHostingView(rootView: LauncherView(model: model))
        host.sizingOptions = []
        // Round the real window surface so corners and shadow match the SwiftUI shape.
        host.wantsLayer = true
        host.layer?.cornerRadius = Theme.corner
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        panel = LauncherPanel(contentView: host)
        panel.delegate = self
        model.panelSurface.refreshTitle()
        sizeSub = model.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.resizePanel()
                self?.resizeOverlay()
            }

        // A click in a split pane (terminal, page or file) focuses that pane.
        // The panel and every tab window are windows of Varnick's: each event acts on the window it came in (`LauncherModel.surface(for:)`).
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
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
            return self.model.grabDivider(event)
        }

        // Shortcuts (Settings › Shortcuts), caught before the terminal view swallows them.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard let surface = self.model.surface(for: event.window) else {
                // The launcher's overlay is no surface: it takes none of the shortcuts, which act on the tab beneath it. The one that brought it up only keeps it up.
                guard event.window is SearchOverlayWindow else { return event }
                // Typing in it is typing in the panel to Panel access (`refuseWhileBusy`).
                PanelAccess.shared.noteKey(event)
                // A shortcut being recorded (Settings › Shortcuts) takes every key, here as in a window.
                if Settings.shared.recording != nil {
                    Settings.shared.record(event)
                    return nil
                }
                // The Restart Varnick card and the Quit card take every key, as they did in the panel.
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
                // ⌘` and ⌘⇧` do nothing there either: the overlay is closed (esc, or a click) before the keyboard moves to another window.
                guard let action = Settings.shared.action(for: event) else { return event }
                switch action {
                case .backToSearch:
                    // ⌘N over the board, Settings or Resources swaps it for the launcher; over the launcher it only keeps it up.
                    if !self.model.overlayLauncher, let over = self.model.overlaySurface { self.model.askForNewTab(in: over) } else { self.model.focusToken += 1 }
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
            // The board, when the panel has no tab to hide, is the panel's: a tab window has none, and its keys reach its own tab.
            let inPanel = surface.isPanel
            // The Restart Varnick card takes every key, and so does the Quit card: asked over a window, they are answered in the overlay, and a key that lands in a window of Varnick's
            // while one is up (the keyboard left the overlay) is theirs too.
            if self.model.answerRestartKey(event) { return nil }
            if self.model.answerQuitKey(event) { return nil }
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
            if inPanel {
                // The board takes its keys, and the End session key, before the shortcuts: ⌘W never reaches the tab underneath.
                if self.model.showingBoard, self.model.board.key(event) { return nil }
            }
            // A key no shortcut takes may be the Edit menu's, which a Chromium page would keep from it.
            guard let action = settings.action(for: event), self.perform(action, in: surface) else { return ChromiumPage.giveMenuKey(event) ? nil : event }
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

    /// Runs a shortcut in the window the key was pressed in (the panel or a tab window); false lets the key through (e.g. a session action with no session).
    /// Settings, Resources and the board are overlays over the window the key was pressed in.
    private func perform(_ action: ShortcutAction, in surface: TabSurface) -> Bool {
        if action.isGlobal { return false }   // registered as hotkeys, not local shortcuts
        let inSession = model.showsTerminal
        let inPanel = surface.isPanel
        switch action {
        case .settings: model.toggleSettings(from: surface)
        case .resources: model.toggleResources(from: surface)
        case .backToSearch where !inPanel: model.askForNewTab(in: surface)
        case .newWindow: model.newWindow()
        case .moveTabToWindow where inSession: model.askMove()
        case .movePane where inSession: model.askMovePane()
        case .closeTabWindow: return model.closeKeyWindow()
        // Swallowed with only one window up, as ⌘⇧[ is with one tab: the key must not reach the pane.
        case .nextWindow: model.focusWindow(by: 1)
        case .previousWindow: model.focusWindow(by: -1)
        case .backToSearch where inSession: model.askForNewTab(in: surface)
        case .newTerminalTab: model.newTerminalTab()
        case .renameTab where inSession: model.beginRename()
        // A tab window with no tab has no pane to end: the key closes the window, as its close button does (the keyboard goes where closing a keyed window sends it).
        case .endPane where !inPanel && surface.shown == nil: model.closeWindow(surface)
        case .endPane where inSession: model.endClaude()
        case .doneSession where inSession: return model.requestDoneActive()
        case .restartSession where inSession: return model.requestRestartActive()
        case .paste where inSession && model.activeSession.map({ $0.isClaude || $0.isShell }) == true:
            model.activeSession?.paste()
        case .previousTab: model.cycleSession(-1)
        case .nextTab: model.cycleSession(1)
        case .toggleFiles where inSession: model.toggleFiles()
        // From a window with tabs the board is an overlay over it (`toggleBoard(from:)`), as the launcher is for ⌘N.
        case .sessionBoard: model.toggleBoard(from: surface)
        case .splitSideBySide where inSession: model.askSplit(.sideBySide)
        case .splitStacked where inSession: model.askSplit(.stacked)
        case .focusLeft where inSession: model.moveFocus(.left)
        case .focusDown where inSession: model.moveFocus(.down)
        case .focusUp where inSession: model.moveFocus(.up)
        case .focusRight where inSession: model.moveFocus(.right)
        // No tab on screen (an empty tab window, the panel on its search, Settings or the board): the window is the pane, and the key crosses to the window that way, else goes on.
        case .focusLeft: return model.focusAcrossWindows(.left)
        case .focusDown: return model.focusAcrossWindows(.down)
        case .focusUp: return model.focusAcrossWindows(.up)
        case .focusRight: return model.focusAcrossWindows(.right)
        case .swapLeft where inSession: model.swapPane(.left)
        case .swapDown where inSession: model.swapPane(.down)
        case .swapUp where inSession: model.swapPane(.up)
        case .swapRight where inSession: model.swapPane(.right)
        // A tab with one pane has nothing to maximize: the key goes on to the pane.
        case .maximizePane where inSession: return model.toggleMaximize()
        case .webAddress: return model.webAction { $0.editingAddress = true }
        case .webReload: return model.webAction(includingRemoteFiles: true) { $0.reload() }
        case .fontBigger: Settings.shared.adjustFont(0.5)
        case .fontSmaller: Settings.shared.adjustFont(-0.5)
        case .fontReset: Settings.shared.fontSize = Settings.defaultFontSize
        default: return false
        }
        return true
    }

    private func registerHotKey() {
        let settings = Settings.shared
        hotKey = nil   // unregister first: the new combo may be the same keys
        listenHotKey = nil
        voiceHotKey = nil
        recordHotKey = nil
        registerSpaceHotKeys()
        guard settings.recording == nil else { return }
        if let combo = settings.combo(.toggleLauncher) {
            // ⌃Space conflicts with "Select previous input source" if that macOS shortcut is on.
            hotKey = HotKey(id: Self.toggleHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                // Once used, the first-launch line on the empty panel is not shown again (`LauncherModel.showsFirstRunHint`).
                if !settings.hotkeyUsed { settings.hotkeyUsed = true }
                self?.toggle()
            }
            showItem?.title = "Show Varnick (\(combo.label))"
        }
        // Unavailable (below macOS 26) is set once in `Listener.init`, so there the key is left unregistered.
        if case .unavailable = Listener.shared.state {} else if let combo = settings.combo(.toggleListening) {
            listenHotKey = HotKey(id: Self.listenHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { Listener.shared.toggle() }
        }
        // Registered whatever Listening and Hey Varnick are doing: where voice mode can't start, the key gives the refusal sound.
        if let combo = settings.combo(.toggleVoiceMode) {
            voiceHotKey = HotKey(id: Self.voiceHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                self?.spoken?.toggleVoiceMode(from: .key)
            }
        }
        // Left unregistered below macOS 26, as Listening's is. Without Screen Recording it is registered, and the key beeps while the menu item says why.
        if case .unavailable = Listener.shared.state {} else if let combo = settings.combo(.recordCall) {
            recordHotKey = HotKey(id: Self.recordHotKeyID, keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { ScreenRecorder.shared.toggle() }
        }
        showListening(Listener.shared.state)
        showRecording()
    }

    /// ⌃⌥ and a digit for each Space that exists, as bound, and none while there is one Space (`Spaces.registeredKeys`). Off while recording, as the others are.
    private func registerSpaceHotKeys() {
        spaceHotKeys = []
        ScreenKeys.registeredSpaceDigits = []
        guard Settings.shared.recording == nil else { return }
        for digit in Spaces.registeredKeys(spaceCount: model.spaces.count) {
            guard let action = ShortcutAction.allCases.first(where: { $0.spaceDigit == digit }), let combo = Settings.shared.combo(action) else { continue }
            spaceHotKeys.append(HotKey(id: Self.spaceHotKeyBase + UInt32(digit), keyCode: Int(combo.keyCode), modifiers: combo.carbonModifiers) { [weak self] in
                self?.goToSpace(digit: digit)
            })
            ScreenKeys.registeredSpaceDigits.append(digit)
        }
    }

    /// The Space ⌃⌥`digit` reaches. Pressed while Varnick is hidden it shows Varnick on that Space; the current Space's key brings its windows forward.
    private func goToSpace(digit: Int) {
        guard let id = Spaces.space(forDigit: digit, among: model.spaces) else { return }
        goToSpace(id)
    }

    /// Nothing while the Restart or Quit card is up, as ⌘` does: a switch makes another window key, which cancels the Quit card.
    private func goToSpace(_ id: UUID) {
        guard !model.askingRestart, !model.askingQuit else { return }
        if id != model.currentSpaceID { return model.switchSpace(to: id) }
        if panel.isVisible { bringToFront() } else { show() }
    }

    /// Written by the SIGTERM handler, which may call only async-signal-safe functions: `write` to this pipe is one.
    private nonisolated(unsafe) static var terminatePipe: Int32 = -1
    /// The pipe's reader, held for Varnick's life: a dispatch source nothing references is released, and a SIGTERM then only fills the pipe.
    private nonisolated(unsafe) static var terminateSource: DispatchSourceRead?

    /// What a SIGTERM does (`make run`, `scripts/restart.sh` and `make stop` end Varnick with one): saved audio is closed and a screen
    /// recording asked to stop (`SavedAudio.closeAll`), then `_exit(0)`, and nothing else. No `applicationWillTerminate` and nothing that ends a session, so app servers and zmx sessions survive a
    /// restart as `restartImpact` says; anything added here changes that. A handler, not SIG_IGN with a signal source: an ignored
    /// signal stays ignored in every child Varnick execs, a handled one is reset by exec. Set up once, at launch.
    nonisolated private static func onTerminate() {
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { return NSLog("Varnick: no pipe for SIGTERM; a restart may leave saved audio unreadable") }
        for fd in fds { _ = fcntl(fd, F_SETFD, FD_CLOEXEC) }
        _ = fcntl(fds[1], F_SETFL, O_NONBLOCK)
        terminatePipe = fds[1]
        let source = DispatchSource.makeReadSource(fileDescriptor: fds[0], queue: DispatchQueue(label: "com.zabaca.varnick.sigterm"))
        source.setEventHandler {
            SavedAudio.closeAll()
            _exit(0)
        }
        source.resume()
        terminateSource = source
        signal(SIGTERM) { _ in
            var byte: UInt8 = 1
            _ = write(AppDelegate.terminatePipe, &byte, 1)
        }
    }

    /// What a quit does is `SelfUpdate.quitAction`'s to say (where-it-breaks, Quit). Sparkle's installer ending Varnick for an update gets Varnick's own
    /// Restart question; Not now answers it with no, and the update installs the next time Varnick quits. The person's own Quit (the menu's, ⌘Q with the
    /// menu open) gets the Quit card while a session runs: keep the sessions running, or end them. A quit that follows an answer goes through as
    /// answered. Every other quit goes straight through and ends nothing: the system's at logout, restart or shutdown, another app's, a script's.
    ///
    /// A quit that asks is cancelled at once and its card asked in the ordinary run loop; the answer quits again (`quit(answered:)`). Holding the quit with
    /// `.terminateLater` would leave AppKit in its modal run loop while the card waits, perhaps for hours, which stops every timer in the default mode (the
    /// exit watch of a Claude pane, the Chromium engine's), and would hold up a logout. Sparkle's installer stays waiting for Varnick to end, and installs
    /// and relaunches whenever it does.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let answered = quitAnswer
        quitAnswer = nil
        endsSessionsAtQuit = false
        // Read only where it decides (it asks zmx, so never for the system's quit), and the list that made the card ask is the list it shows.
        var counted: [LauncherModel.QuitSession] = []
        func sessionsRun() -> Bool {
            counted = model.quitSessions()
            return !counted.isEmpty
        }
        switch SelfUpdate.quitAction(Updates.shared.currentQuit(), updateWaiting: Updates.shared.updateWaiting, updaterFolder: Updates.shared.updaterFolder,
                                     answered: answered, sessionsRunning: sessionsRun()) {
        case .goThrough:
            return .terminateNow
        case .endSessions:
            endsSessionsAtQuit = true
            return .terminateNow
        case .askUpdateQuestion:
            askUpdateRestart()
            return .terminateCancel
        case .askQuitCard:
            askQuit(counted)
            return .terminateCancel
        }
    }

    /// Set by an answer that quits (Restart Varnick on the update's question, Keep Running or End Sessions on the Quit card), so the quit that follows
    /// goes through as answered.
    private var quitAnswer: SelfUpdate.QuitAnswer?
    /// The quit going through follows End Sessions: `applicationWillTerminate` ends every session that counts. No other quit sets it.
    private var endsSessionsAtQuit = false

    /// The update's Restart question, for Sparkle's quit and for the menu's Restart Varnick while an update waits (`LauncherModel.askRestart`).
    func askUpdateRestart() {
        // It takes the Quit card's place when that shows: the installer's quit, or the menu's update line, came meanwhile.
        if model.askingQuit { swapCards { model.answerQuit(.cancel) } }
        raisePanelForCard()
        model.askRestart(forUpdate: { [weak self] go in
            if go { self?.quit(answered: .installUpdate) } else { self?.cardAnsweredNo() }
        })
    }

    /// The Quit card, for the person's own Quit while sessions run (option 06 of `restart-ends-sessions`). A second Quit while it shows leaves it as it
    /// is, in front. It takes the place of a Restart card or the update's question; an update then still waits for the next quit, which the card says
    /// this one is.
    private func askQuit(_ sessions: [LauncherModel.QuitSession]) {
        guard !model.askingQuit else {
            // A click in another app cancels the Quit card, so it should never wait without the keyboard; if it does, the second Quit brings it forward.
            if overlay?.isKeyWindow != true { bringToFront(keying: model.overlaySurface) }
            return
        }
        if model.askingRestart { swapCards { model.cancelRestart() } }
        raisePanelForCard()
        model.askQuit(sessions, installsUpdate: Updates.shared.updateWaiting) { [weak self] answer in
            switch answer {
            case .keepRunning: self?.quit(answered: .keepRunning)
            case .endSessions: self?.quit(answered: .endSessions)
            case .cancel: self?.cardAnsweredNo()
            }
        }
    }

    /// Brings Varnick up for a card a quit asks, in front of every app: the card itself is an overlay over the window that has the keyboard (`LauncherModel.openCardOverlay`, which the
    /// caller asks next), over the panel when none has. The update's question comes up by itself and may wait for hours: it is not cancelled by a
    /// click elsewhere, and so floats over every app until answered. The Quit card is one the person just asked for, as the menu's Restart card is; a click in another
    /// app cancels it (`windowDidResignKey`).
    private func raisePanelForCard() {
        // The update's question comes up by itself, perhaps while the person types in a pane: whether a window of Varnick's had the keyboard, and which, is kept for an answer
        // that puts it back (`cardAnsweredNo`). A second ask while a card shows keeps the first's.
        if beforeQuestion == nil {
            let had = panel.isVisible && spaceHasKey
            beforeQuestion = had
            cardCameFrom = had ? model.keySurface : nil
        }
        // Varnick already up with the keyboard in one of its windows is left as it is: `show` would reset a typed search and move the keyboard. Hidden, or with the keyboard in another
        // app, it is shown with the keyboard in the panel, and the card comes up over that.
        if !(panel.isVisible && spaceHasKey) { show(keying: model.panelSurface) }
        // A card is always asked in front of every app, each time it is asked, for the panel `show` was not called for: one already up with the keyboard may sit
        // behind another app's window if Varnick's activation has not taken (`putPanelInFront`).
        putPanelInFront()
    }

    /// The panel in front of every app's windows at its level, whether or not Varnick is the active app. `makeKeyAndOrderFront` alone gives the
    /// panel the keyboard but may leave it behind the active app's window when Varnick's activation has not taken: from the status menu the update's question got
    /// the keyboard behind Finder, where ↩ or esc answered a question nobody could read (seen in a virtual machine, macOS 26, 2026-12-02, when the panel could be
    /// pinned to the normal level; not seen since it only floats). The keyboard is not touched here.
    private func putPanelInFront() {
        panel.orderFrontRegardless()
    }

    /// Whether a window of Varnick's had the keyboard when a quit's card came up, while the card shows, and which: where an answer of no puts it back.
    private var beforeQuestion: Bool?
    private var cardCameFrom: TabSurface?
    /// A card is being closed with the panel left to its caller (`swapCards`): another card takes its place, or the Quit card goes because the keyboard left
    /// (`windowDidResignKey`). The card's no then does nothing to the panel.
    private var swappingCards = false

    private func swapCards(_ close: () -> Void) {
        swappingCards = true
        close()
        swappingCards = false
    }

    /// The update's question was answered no, or the Quit card cancelled: by ↩, enter or esc (esc alone on the Quit card), or the button (the card is still
    /// on a visible Space), or by the Space being hidden (the hotkey: `hide` has already ordered it out), or, for the Quit card, by a click in another
    /// app (`windowDidResignKey`, which cancels the card alone and so never reaches here). What follows is `SelfUpdate.afterNotNow`: a
    /// person who was in a window of Varnick's, and still is (the card had the keyboard when it was answered), keeps it, with the keyboard back in the pane that had it,
    /// since hiding it would send the keys still being typed to the app behind; any other way, it hides as it always did.
    private func cardAnsweredNo() {
        guard !swappingCards else { return }
        let before = beforeQuestion
        let from = cardCameFrom
        beforeQuestion = nil
        cardCameFrom = nil
        let answer: SelfUpdate.NotNowAnswer = panel.isVisible ? .answered : .panelHidden
        switch SelfUpdate.afterNotNow(answer, panelWasKey: before ?? false, panelIsKeyNow: model.cardHadKeyboard) {
        case .hide:
            hide()
        case .stayUp:
            // Varnick keeps the keyboard, so it stays where what is typed can be seen.
            putPanelInFront()
            // After the card has left the view, so the pane takes the keyboard and not what the card's overlay held: to the window it had, else the panel (a window of a Space switched
            // away from while the card showed is ordered out, and bringing it forward would show it).
            let cameFrom: Spaces.Place<ObjectIdentifier>? = from.map { $0.isPanel ? .panel : .window(ObjectIdentifier($0)) }
            let place = Overlays.keyboardAfterNo(cameFrom: cameFrom, inCurrentSpace: from.map { model.isInCurrentSpace($0) } ?? false)
            var target = model.panelSurface
            if case .window = place, let from { target = from }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.panel.isVisible else { return }
                self.model.showSpace(target, false)
            }
        }
    }

    /// Quits again after an answer that quits, marked so `applicationShouldTerminate` lets it through as answered.
    private func quit(answered answer: SelfUpdate.QuitAnswer) {
        beforeQuestion = nil
        cardCameFrom = nil
        quitAnswer = answer
        NSApp.terminate(nil)
        // Reached only when that quit did not go through: an answer never waits for a later quit, which is asked afresh.
        quitAnswer = nil
        endsSessionsAtQuit = false
    }

    func applicationWillTerminate(_ note: Notification) {
        // Save open tabs as they are. Every pane's process runs in zmx and outlives the app; one outside it (zmx missing) dies with the app.
        PeerManager.shared.stop()
        // End Sessions on the Quit card, and no other quit: what must be on record before the save, then the sessions themselves after it.
        let ending = endsSessionsAtQuit ? model.sessionsToEndAtQuit() : []
        model.saveSessions()
        model.quitting = true
        if !ending.isEmpty {
            // Waits until zmx lists none of them, or the exit would outrun it. `quitting` is set, so a pane whose session ends here closes no tab:
            // the tabs come back at the next launch as after a restart of the Mac.
            let left = Zmx.endConfirmed(all: ending)
            if !left.isEmpty { NSLog("Varnick: zmx still listed \(left.count) of \(ending.count) sessions when Varnick quit after End Sessions") }
        }
        // Saved audio's open files, or the run in progress is unreadable; a screen recording is asked to stop too.
        SavedAudio.closeAll()
        ChromiumEngine.shutdown()
    }

    @objc func showFromMenu() { show() }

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
    private func showNotices(_ notices: [SessionNotifier.Notice]) {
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
    private func showUpdateLine() {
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

    /// Shows the panel on the notice's pane, over the board or Settings if either is open.
    @objc func openNotice(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID else { return }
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
        // A tab in a tab window comes up there (`activate` brought it forward), not in the panel.
        if let pane = model.claudePane(id), let tab = model.tabs.first(where: { $0.contains(pane) }), !model.surface(of: tab).isPanel {
            model.notifier.clear(id)
            return
        }
        show(keying: model.panelSurface)
        model.notifier.clear(id)
    }

    /// Shows Settings on a section, from a notice: over the window that has the keyboard, else over the panel, which is shown first.
    private func showSettings(_ section: SettingsSection) {
        UserDefaults.standard.set(section.rawValue, forKey: "settingsSection")
        if !(panel.isVisible && spaceHasKey) { show(keying: model.panelSurface) }
        if !model.showingSettings { model.toggleSettings() }
    }

    /// Nothing restarts until the card is confirmed. The card takes the Quit card's place when that shows.
    @objc func restartFromMenu() {
        if model.askingQuit {
            swapCards { model.answerQuit(.cancel) }
            beforeQuestion = nil
            cardCameFrom = nil
        }
        // Varnick up with the keyboard in a window keeps it there, and the card comes up over that window; else it is shown first, the card over the panel.
        if !(panel.isVisible && spaceHasKey) { show(keying: model.panelSurface) }
        model.askRestart()
    }

    @objc func checkForUpdatesFromMenu() { Updates.shared.checkNow() }

    @objc func showTranscript() {
        model.openTranscript()
        show(keying: model.panelSurface)
    }

    /// The one place the menu bar icon is drawn from: Listening's state, voice mode's and whether Varnick is busy with a request. Its description and
    /// tooltip name the state. While Varnick works or speaks in voice mode the red pulses, unless Reduce motion is on.
    private func showIcon() {
        let look: FoldMark.MenuLook
        switch voiceLook {
        case .off: look = recordingNow ? .recording : listeningNow ? .listening : .off
        case .waiting: look = .voiceWaiting
        case .busy: look = .voiceBusy(dimmed: pulseDimmed)
        }
        statusItem.button?.image = FoldMark.menuBarImage(look)
        statusItem.button?.toolTip = look == .off ? nil : look.description
        let pulsing = voiceLook == .busy && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if pulsing, pulse == nil {
            // In the common modes, so it goes on while the menu is open.
            let timer = Timer(timeInterval: Self.pulseEvery, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.pulseDimmed.toggle()
                    self?.showIcon()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            pulse = timer
        } else if !pulsing, let timer = pulse {
            timer.invalidate()
            pulse = nil
            pulseDimmed = false
        }
    }

    /// Voice mode changed (`SpokenRequests.look`): the icon and the menu item follow.
    private func showVoiceMode(_ look: SpokenRequests.ModeLook) {
        voiceLook = look
        showIcon()
        showVoiceItem()
    }

    /// The menu item: Start or End Voice mode with the key's label, disabled with the reason when it can't start.
    private func showVoiceItem() {
        let active = spoken?.voiceModeActive ?? false
        let keySuffix = Settings.shared.combo(.toggleVoiceMode).map { " (\($0.label))" } ?? ""
        let why = active ? nil : spoken?.cannotStartVoiceMode
        voiceItem.title = (active ? "End Voice mode" : "Start Voice mode") + keySuffix + (why.map { " (\($0))" } ?? "")
        voiceItem.isEnabled = active || why == nil
    }

    /// The recorder changed: the icon shows it over the listening look (voice mode's red still wins), and the menu item says what a click does, with the
    /// key's label, or why nothing can start.
    private func showRecording() {
        let recorder = ScreenRecorder.shared
        recordingNow = recorder.isRecording
        showIcon()
        let keySuffix = Settings.shared.combo(.recordCall).map { " (\($0.label))" } ?? ""
        recordItem.title = recorder.menuAction + keySuffix + (recorder.menuNote.map { " (\($0))" } ?? "")
        recordItem.toolTip = recorder.rowDetail
        recordItem.isEnabled = recorder.menuEnabled
    }

    /// The icon shows at a glance whether Varnick is off, listening or in voice mode; the menu item says what a click
    /// does, or why listening isn't running.
    private func showListening(_ state: Listener.State) {
        listeningNow = state.isListening
        showIcon()
        showVoiceItem()
        let available: Bool
        if case .unavailable = state { available = false } else { available = true }
        let keySuffix = available ? Settings.shared.combo(.toggleListening).map { " (\($0.label))" } ?? "" : ""
        listenItem.title = state.action.capitalized + keySuffix + (state.note.map { " (\($0))" } ?? "")
        listenItem.toolTip = state.detail
        listenItem.isEnabled = available
    }

    // The panel and the tab windows are one Space (where-it-breaks, Windows): shown and hidden together, floating, and hidden only when the person says so. "Visible" is the
    // panel's: the tab windows are up exactly while it is, so every reader of the panel's visibility (`SessionBoard.panelIsVisible`) reads the Space's.

    /// Whether one of the Space's windows has the keyboard.
    private var spaceHasKey: Bool {
        guard let key = NSApp.keyWindow else { return false }
        return key is LauncherPanel || key is TabWindow || key is SearchOverlayWindow
    }

    /// A visible Space that has no key window (the person is in another app) comes to the front rather than hiding.
    func toggle() {
        if !panel.isVisible { show() }
        else if !spaceHasKey { bringToFront() }
        else { hide() }
    }

    /// Shows the panel and every tab window, each tab window where it was. The keyboard goes to `surface`, else to the window that had it when the Space last hid, else
    /// the panel.
    func show(keying surface: TabSurface? = nil, forWindowSearch: Bool = false) {
        // The window a search was brought up for (⌘N in a tab window) keeps its claim only for that show: any other way of showing the panel clears it.
        // The launcher's overlay keeps the window it is over (`openSearchOverlay`) as long as it is up.
        if !forWindowSearch, model.overlaySurface == nil { model.searchTarget = nil }
        // Running Claude sessions survive hide/show; only reset the search.
        if model.panelSession == nil, !forWindowSearch { model.reset() }
        placePanel()
        bringToFront(keying: forWindowSearch ? model.panelSurface : surface)
    }

    /// The whole Space in front, the panel above the tab windows (by level).
    /// `spaceWasUp` is a tab shown or a window keyed in a Space that is already up: only the window that takes the keyboard is raised, and the others stay as they are.
    private func bringToFront(keying requested: TabSurface? = nil, spaceWasUp: Bool = false) {
        NSApp.activate(ignoringOtherApps: true)
        let key = model.keyTarget(requested)
        // The current Space's windows only: those of the others stay ordered out (`LauncherModel.switchSpace`).
        if !spaceWasUp { for surface in model.currentSpaceWindows where surface !== key { surface.window?.orderFrontRegardless() } }
        if model.overlaySurface != nil, let overlay, overlay.isVisible {
            // The launcher's overlay is up (the person came back to Varnick, or a window came forward under it): the keyboard is in its field, not in a window beneath.
            if !spaceWasUp { putPanelInFront() }
            overlay.makeKeyAndOrderFront(nil)
            model.focusToken += 1
        } else if key.isPanel {
            panel.makeKeyAndOrderFront(nil)
            putPanelInFront()
            // A tab under the board or Settings isn't on screen, so it doesn't take focus.
            if model.panelShowsTerminal, let session = model.panelSession {
                session.focus()
            } else {
                model.focusToken += 1
            }
        } else {
            key.window?.makeKeyAndOrderFront(nil)
            if !spaceWasUp { putPanelInFront() }
            if let tab = key.shown { tab.focus(tab.focused) }
        }
        if !spaceWasUp { model.panelDidShow() }
    }

    /// Orders every window of the Space out. Which window had the keyboard is kept: AppKit hands it to another window as one goes, which must not become the one a show
    /// gives it back to.
    private func orderOutSpace() {
        let keyed = model.lastKeyed
        // A tab being dragged ends with the Space: its ghost would stay up with nothing to drop on.
        model.tabDrag.cancel()
        // The launcher's overlay goes with the Space, and no window is given the keyboard on its way out. A name being typed into a Space's row is dropped.
        model.closeSearchOverlay()
        model.endSpaceRename(refocusing: false)
        for surface in model.windowSurfaces { surface.window?.orderOut(nil) }
        panel.orderOut(nil)
        model.lastKeyed = keyed
    }

    /// The Space goes only when the person says so: the show/hide shortcut, esc in the panel's own search (not in the launcher's overlay, which esc only closes), a result opened in another app, or
    /// a card answered with the panel not theirs (`cardAnsweredNo`). The keyboard leaving Varnick for another app hides nothing.
    /// What the panel was before a quit's card is forgotten first, so the card's cancel (`windowDidResignKey` runs inside `orderOut`) has nothing to put back.
    func hide() {
        model.searchTarget = nil
        beforeQuestion = nil
        cardCameFrom = nil
        orderOutSpace()
        model.cancelRestart()
        model.answerQuit(.cancel)
    }

    // MARK: Position

    // Search keeps a fixed width and grows downward from a remembered top-left corner.
    // The terminal has its own remembered frame and can be resized (edges or tools like
    // Rectangle), so placing it never moves the search spot and vice versa.
    private static let positionKey = "panelTopLeft"
    private static let terminalFrameKey = "terminalFrame"
    private static let terminalMinSize = NSSize(width: 480, height: 260)
    private var placing = false
    private var terminalLayout = false

    private func placePanel() {
        placing = true
        defer { placing = false }
        terminalLayout = model.panelShowsTerminal
        if terminalLayout {
            panel.styleMask.insert(.resizable)
            panel.minSize = Self.terminalMinSize
            panel.setFrame(savedTerminalFrame() ?? defaultTerminalFrame(), display: true)
        } else {
            panel.styleMask.remove(.resizable)
            panel.minSize = .zero
            var frame = panel.frame
            frame.size = NSSize(width: LauncherModel.panelWidth, height: model.panelHeight)
            panel.setFrame(frame, display: true)
            panel.setFrameTopLeftPoint(searchTopLeft())
        }
        panel.invalidateShadow()
    }

    private func searchTopLeft() -> NSPoint {
        if let saved = UserDefaults.standard.string(forKey: Self.positionKey).map(NSPointFromString),
           NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(saved) }) {
            return saved
        }
        let f = NSScreen.main?.visibleFrame ?? .zero
        return NSPoint(x: f.midX - LauncherModel.panelWidth / 2, y: f.maxY - f.height * 0.2)
    }

    private func savedTerminalFrame() -> NSRect? {
        guard let saved = UserDefaults.standard.string(forKey: Self.terminalFrameKey).map(NSRectFromString),
              NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) else { return nil }
        return saved
    }

    /// Hangs from the search spot at the classic size.
    private func defaultTerminalFrame() -> NSRect {
        let topLeft = searchTopLeft()
        let height = model.panelHeight
        return NSRect(x: topLeft.x, y: topLeft.y - height, width: LauncherModel.panelWidth, height: height)
    }

    /// Double-click on the chrome: back to the default spot (and size, for the terminal).
    func resetPanelPosition() {
        UserDefaults.standard.removeObject(forKey: terminalLayout ? Self.terminalFrameKey : Self.positionKey)
        placePanel()
    }

    /// The panel stays up while another app is frontmost, so it can be clicked there: make Varnick the active
    /// app so the panel comes forward and the Edit menu shortcuts reach its panes.
    func windowDidBecomeKey(_ notification: Notification) {
        // The launcher's overlay is no window the Space gives the keyboard back to: the window under it is.
        if notification.object as? NSWindow !== overlay {
            model.lastKeyed = model.panelSurface
            model.spaceWindowBecameKey()
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The panel stays up without the keyboard: a divider's highlight and cursor go with it (`DividerGrab`). The Quit card, an overlay, goes with its keyboard (below): a click in
    /// another app is Cancel, so the card is not left waiting with nobody to answer it. Only the card goes; the windows and the keyboard stay as the person left them.
    func windowDidResignKey(_ notification: Notification) {
        if let overlay, notification.object as? NSWindow === overlay {
            // The Quit card is the person's alone while they look at it: the keyboard leaving it for another app, or another window of Varnick's, is Cancel. Only the card goes.
            if model.askingQuit, !swappingCards {
                beforeQuestion = nil
                cardCameFrom = nil
                swapCards { model.answerQuit(.cancel) }
                return
            }
            return overlayResignedKey()
        }
        model.panelTab?.dividers.release()
    }

    // The panel's frame is the one remembered: the overlay, which the delegate also serves, is placed afresh each time it comes up.
    func windowDidMove(_ notification: Notification) { if notification.object as? NSWindow === panel { rememberFrame() } }
    func windowDidResize(_ notification: Notification) { if notification.object as? NSWindow === panel { rememberFrame() } }

    private func rememberFrame() {
        guard !placing, panel.isVisible else { return }
        let f = panel.frame
        if terminalLayout {
            UserDefaults.standard.set(NSStringFromRect(f), forKey: Self.terminalFrameKey)
        } else {
            UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: f.minX, y: f.maxY)), forKey: Self.positionKey)
        }
    }

    /// Switching between search and terminal swaps frames; within search, grow/shrink
    /// downward, keeping the search field where it is.
    func resizePanel() {
        if model.panelShowsTerminal != terminalLayout {
            placePanel()
            return
        }
        guard !terminalLayout else { return }   // the terminal keeps the user's size
        var frame = panel.frame
        let height = model.panelHeight
        guard frame.height != height else { return }
        placing = true
        defer { placing = false }
        frame.origin.y += frame.height - height
        frame.size.height = height
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    // MARK: The launcher's overlay

    /// The launcher's overlay (`LauncherModel.openSearchOverlay`): made once and kept; it is up exactly while `model.overlaySurface` is set.
    private var overlay: SearchOverlayWindow?

    /// Brings the overlay up over `surface` with the keyboard in it: the launcher's, its top where `SearchOverlay.topLeft` puts it (it stays there: `resizeOverlay`), or the board's, centred on the window.
    private func presentOverlay(over surface: TabSurface) {
        let window: SearchOverlayWindow
        if let overlay { window = overlay } else {
            window = SearchOverlayWindow()
            window.delegate = self
            overlay = window
        }
        // A new view each time: its `onAppear` puts the keyboard in the field, and a view left in the hidden window would answer the model's changes meanwhile.
        let root: AnyView
        switch model.overlayContent {
        case .board: root = AnyView(BoardOverlayView(model: model))
        case .settings, .resources, .card: root = AnyView(ViewOverlayView(model: model))
        case .launcher: root = AnyView(LauncherView(model: model, overlay: true))
        }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        host.wantsLayer = true
        host.layer?.cornerRadius = Theme.corner
        host.layer?.cornerCurve = .continuous
        host.layer?.masksToBounds = true
        window.contentView = host
        let under: NSWindow? = surface.isPanel ? panel : surface.window
        let screen = under?.screen ?? NSScreen.main
        if model.overlayContent != .launcher {
            // The board, Settings, Resources or a card: its own size, centred on the window it was asked in, cut down to that window's display (`BoardOverlay.frame`).
            let size = model.overlayViewSize
            var frame = NSRect(x: window.frame.minX, y: window.frame.minY, width: size.width, height: size.height)
            if let under, let screen {
                frame = CGRect(BoardOverlay.frame(over: WindowRect(under.frame), size: size, within: WindowRect(screen.visibleFrame)))
            }
            window.setFrame(frame, display: true)
            window.invalidateShadow()
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            // A card is in front of every app each time it is asked, even where Varnick's activation has not taken.
            if model.overlayContent == .card { window.orderFrontRegardless() }
            return
        }
        var top = NSPoint(x: window.frame.minX, y: window.frame.maxY)
        var height = model.searchPanelHeight
        if let under, let screen {
            // The list shown first (the tabs, recent sessions) can be taller than a search's results: room is kept for the taller.
            let place = SearchOverlay.topLeft(over: WindowRect(under.frame), width: LauncherModel.panelWidth, field: LauncherModel.searchHeight,
                                              reserve: max(LauncherModel.overlayReserve, height), within: WindowRect(screen.visibleFrame))
            top = NSPoint(x: place.x, y: place.top)
            height = SearchOverlay.height(wanted: height, top: place.top, within: WindowRect(screen.visibleFrame))
        }
        window.setFrame(NSRect(x: top.x, y: top.y - height, width: LauncherModel.panelWidth, height: height), display: true)
        window.invalidateShadow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Takes the overlay down. The keyboard goes to `surface`'s window and its tab's pane if the overlay had it; nil leaves it to whoever shows next.
    private func dismissOverlay(keying surface: TabSurface?) {
        guard let overlay, overlay.isVisible else { return }
        let hadKey = overlay.isKeyWindow
        overlay.orderOut(nil)
        // The search view goes a turn later: this may run inside one of its own key handlers.
        DispatchQueue.main.async { [weak overlay] in
            if let overlay, !overlay.isVisible { overlay.contentView = NSView() }
        }
        guard hadKey, let surface else { return }
        let window: NSWindow? = surface.isPanel ? panel : surface.window
        guard let window, window.isVisible else { return }
        window.makeKey()
        if let tab = surface.shown, !surface.isPanel || model.panelShowsTerminal { tab.focus(tab.focused) }
    }

    /// Follows the search's height down, its top where it was put, and a card's to its list.
    private func resizeOverlay() {
        guard let overlay, overlay.isVisible, model.overlaySurface != nil else { return }
        // A card is as tall as its list: what it lists may change while it shows. It keeps its middle.
        if model.overlayCard {
            var frame = overlay.frame
            let height = min(CGFloat(model.overlayViewSize.height), (overlay.screen ?? NSScreen.main)?.visibleFrame.height ?? .greatestFiniteMagnitude)
            guard frame.height != height else { return }
            frame.origin.y += (frame.height - height) / 2
            frame.size.height = height
            overlay.setFrame(frame, display: true)
            overlay.invalidateShadow()
            return
        }
        guard model.overlayLauncher else { return }
        var frame = overlay.frame
        var height = model.searchPanelHeight
        if let screen = overlay.screen ?? NSScreen.main {
            height = SearchOverlay.height(wanted: height, top: frame.maxY, within: WindowRect(screen.visibleFrame))
        }
        guard frame.height != height else { return }
        frame.origin.y += frame.height - height
        frame.size.height = height
        overlay.setFrame(frame, display: true)
        overlay.invalidateShadow()
    }

    /// The overlay lost the keyboard: to another window of the Space (a click beneath) it closes, to another app it stays, as the panel does. Settled a turn later, when the new key window is known.
    private func overlayResignedKey() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.model.overlaySurface != nil, self.overlay?.isKeyWindow != true, self.spaceHasKey else { return }
            self.model.closeSearchOverlay()
        }
    }
}

// `Varnick --peer <base64 request>` is what a peer Mac runs over SSH (`PeerRelay` in VarnickPeer, with
// this Mac's side in `MacPeerHost`): it prints one reply and exits, except `attach`, which becomes zmx's
// client, and `watch`, which writes frames until its channel or the session ends. It runs before anything
// of the app starts, and before the migration below (the relay writes no saved state, see `PeerRelay`).
if let i = CommandLine.arguments.firstIndex(of: "--peer"), i + 1 < CommandLine.arguments.count {
    exit(PeerRelay.run(CommandLine.arguments[i + 1], host: MacPeerHost()))
}

// `Varnick --mcp --pane <id> [--screen] [--panel] [--automations] [--panes] [--notify]` is the MCP server every Claude pane starts, with the sets `ClaudeSession.launchClaude` names
// (`ScreenMCP`): JSON-RPC on standard input and output, each tool call one line on the peer socket. The arguments name the sets of tools
// it lists (the screen tools when none is named). It never reads or acts. Like `--peer`, it runs before anything of the app starts, and
// it exits when its input ends.
if CommandLine.arguments.contains("--mcp") {
    let pane = CommandLine.arguments.firstIndex(of: "--pane").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil } ?? ""
    exit(ScreenMCP.run(pane: pane, sets: ScreenMCP.Sets(arguments: CommandLine.arguments)))
}

// `Varnick --channel --pane <id>` is the channel server of the plugin Varnick loads into a Claude pane while Messages between sessions is on (option 01 of
// `sessions-cant-reach-each-other-reliably`; `ChannelPlugin`, `ChannelServer` in VarnickPeer): JSON-RPC on standard input and output that lists no tools
// and pushes each message queued in the pane's folder. It never reads or acts on anything else. Like `--mcp` it runs before anything of the app starts.
if CommandLine.arguments.contains("--channel") {
    let pane = CommandLine.arguments.firstIndex(of: "--pane").flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
    guard let pane, let id = UUID(uuidString: pane) else {
        FileHandle.standardError.write(Data("error: --channel needs --pane <id>\n".utf8))
        exit(2)
    }
    exit(ChannelServer.run(pane: id))
}

// `$VARNICK_APP_MESSAGE --app-message [--port <n>] [--guest]` is the one call a custom app's server has (option 02 of `apps-cant-message-their-session`; `AppMessageCommand`): the text
// on standard input goes to the Claude session the app's pane was split from, and one line says what happened. Like `--mcp` it runs before anything of the app starts. Exit 0: sent;
// 1: refused; 2: Varnick isn't answering.
if CommandLine.arguments.contains("--app-message") {
    exit(AppMessageCommand.run(arguments: CommandLine.arguments))
}

// Short-lived, removed at the rename's Cleanup (docs/problems/name-taken-by-another-launcher/options/01-rename-on-one-branch-and-let-varnick-move-its-own-data.md): every command-line mode (`MacNotMoved`) refuses on a Mac still running Launchy.
// The app's start, which has no `--` argument, doesn't: it migrates instead, at the end of this file.
if !MacNotMoved.isAppStart(CommandLine.arguments), let refusal = MacNotMoved.refusal() {
    FileHandle.standardError.write(Data((refusal + "\n").utf8))
    exit(1)
}

// `Varnick --sync` runs one History sync into the database (VARNICK_DB, else the support folder's) and exits (to build a test database
// for --search). Without VARNICK_DB it refuses while the default database doesn't exist, as `--search`, `--ask` and `--search-eval` do.
// With `--peers` it also reads the paired Macs' session rows and one reply of their pages (the next run
// continues from the cursor kept in that database) into it, over SSH. With `--summaries <n>` it also writes up to n block summaries and up to n
// titles for sessions with no name of their own.
if CommandLine.arguments.contains("--sync") {
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let path = AppDelegate.databasePath
        Task { @MainActor in
            do { try HistorySync.prepare(at: path) } catch { fatalError("\(error.localizedDescription). Check VARNICK_DB.") }
            let embedder = Embedder()
            let server = ModelServerState.forEmbeddings()
            // With `--summaries <n>`, also writes up to n block summaries (ADR 0050) and n titles (ADR 0051), by Text generation's choice; the
            // app writes `HistorySync.summariesPerSync` and `HistorySync.titlesPerSync` in a sync.
            var summaries: HistorySync.SummaryWriter?
            if let at = CommandLine.arguments.firstIndex(of: "--summaries"), at + 1 < CommandLine.arguments.count,
               let count = Int(CommandLine.arguments[at + 1]) {
                let claudeCode = ClaudeCodeState()
                if Settings.shared.activeTextGeneration.runOn == .claude { await claudeCode.checkLogin() }
                summaries = TextGeneration(local: TextGenerator(), server: ModelServerState.forTextGeneration(), claude: claudeCode)
                    .summaryWriter(limit: count, titleLimit: count)
            }
            // On this Mac it embeds either way, as it always did; with Server it sends only while Semantic search is on.
            await HistorySync.run(databasePath: path, embedder: { await HistorySync.chosenEmbedder(embedder, server: server) },
                                  pullingPeers: CommandLine.arguments.contains("--peers"),
                                  embedding: { Settings.shared.activeEmbeddings.runOn == .local || Settings.shared.semanticSearch },
                                  summaries: summaries)
            exit(0)
        }
        RunLoop.main.run()
    }
}

// `Varnick --hook-settings` prints the `--settings` value claude is started with, to run the hooks' shell by hand.
if CommandLine.arguments.contains("--hook-settings") {
    print(ClaudeCommand.hookSettings())
    exit(0)
}

// `Varnick --search "query"` prints the hybrid results of a `?` search for it (it adds the `?`) and exits (debugging / ranking checks).
if let i = CommandLine.arguments.firstIndex(of: "--search"), i + 1 < CommandLine.arguments.count {
    let query = CommandLine.arguments[i + 1]
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        delegate.makeModel()
        delegate.model.query = LauncherModel.searchPrefix + query
        Task { @MainActor in
            while delegate.model.semanticStatus == .pending || delegate.model.rerankStatus == .pending { try? await Task.sleep(for: .milliseconds(20)) }
            let args = CommandLine.arguments
            if let j = args.firstIndex(of: "--json") {
                let n = j + 1 < args.count ? Int(args[j + 1]) ?? 20 : 20
                let rows = delegate.model.results.prefix(n).map {
                    ["title": $0.title, "source": $0.source, "tags": $0.tags,
                     "description": $0.description, "url": $0.url]
                }
                let data = try! JSONSerialization.data(withJSONObject: rows)
                print(String(data: data, encoding: .utf8)!)
            } else {
                let m = delegate.model!
                print("semantic: \(m.semanticStatus)\(m.semanticStatus == .ok ? " (\(m.semanticVia.map { "\($0)" } ?? "-"))" : "")  rerank: \(m.rerankStatus)  relevant: \(m.relevantCount.map(String.init) ?? "-")")
                // Sessions lead, then pages; sessions carry no relevance, since they never reach the reranker.
                for (n, r) in m.results.prefix(m.sessionCount + 10).enumerated() {
                    let rel = r.relevance.map { String(format: "%.2f", $0) } ?? "  - "
                    let similarity = r.similarity.map { String(format: "%.3f", $0) } ?? "  -  "
                    print(String(format: "%2d  %@  %@  %-7@ %-10@ %@", n + 1, rel, similarity, r.source, "\(r.match)", r.title))
                }
                // Every session's similarity, cutoff or not, to tune the cutoff by. Nothing is open in a pane here, so no session is left
                // out of the best one.
                if let (vector, _) = try? await m.embedQuery(query.trimmingCharacters(in: .whitespaces)) {
                    let sessions = m.store.semantic(vector, limit: 8).sessions
                    let cutoff = RelevanceSearch.sessionFloor(sessions, promoted: [])
                    print(String(format: "sessions by meaning, cutoff %.3f (best less %.2f, at least %.2f):", cutoff,
                                 RelevanceSearch.sessionSimilarityMargin, RelevanceSearch.sessionSimilarityMinimum))
                    for s in sessions {
                        print(String(format: "    %.3f %@ %@", s.score, s.score >= cutoff ? "shown" : "     ", m.store.fetch(s.id)?.title ?? ""))
                    }
                }
            }
            exit(0)
        }
        RunLoop.main.run()
    }
}

/// `--generate` reads a file of text, prints what `run` returns and exits, following Text generation's choice.
/// Nothing is downloaded, a server is asked straight away with no Check, and Claude Code is called with no fallback.
func runTextCommand(_ run: @escaping @MainActor (String, any TextGenerating, String) async throws -> String) {
    guard let i = CommandLine.arguments.firstIndex(of: "--generate"), i + 1 < CommandLine.arguments.count else { return }
    MainActor.assumeIsolated {
        Task { @MainActor in
            guard let text = try? String(contentsOfFile: CommandLine.arguments[i + 1], encoding: .utf8) else {
                print("Can't read \(CommandLine.arguments[i + 1])")
                exit(1)
            }
            let active = Settings.shared.activeTextGeneration
            let generator: any TextGenerating
            let place: String
            switch active.runOn {
            case .claude:
                generator = ClaudeCodeState()
                place = "Claude Code"
            case .local:
                let local = TextGenerator()
                guard local.isReady else { print("Text generation isn't installed: \(local.state)"); exit(1) }
                generator = local
                place = "this Mac"
            case .server:
                guard let name = ModelServer.name(of: active.address) else {
                    print("Text generation has no server address: set one in Settings › Models, or VARNICK_TEXT_GENERATION=<address>")
                    exit(1)
                }
                generator = ServerGenerator(address: active.address, model: active.model, timeout: 60)
                place = "the server \(name)"
            }
            do {
                print(try await run(text, generator, place))
                exit(0)
            } catch {
                print("Failed: \(error.localizedDescription)")
                exit(1)
            }
        }
        RunLoop.main.run()
    }
}

// `Varnick --generate <file>` sends the file's text as one user message and prints the reply, where it was made and the times:
// the load too on this Mac, which a server doesn't have. With Claude Code: the shell read, and the call split into `bun`'s start, the
// time to the result and the API's share, which says whether a deadline or a warm helper is worth it.
runTextCommand { text, generator, place in
    let clock = ContinuousClock()
    var times = ""
    if let local = generator as? TextGenerator {
        times = "load \(try await clock.measure { _ = try await local.loaded() }), "
    }
    // The login shell is read once, here, as at launch.
    if let claude = generator as? ClaudeCodeState {
        times = "shell \(await clock.measure { _ = await claude.environment() }), "
    }
    var reply = ""
    let generation = try await clock.measure { reply = try await generator.generate(text, maxTokens: 512) }
    var split = ""
    if let outcome = (generator as? ClaudeCodeState)?.lastOutcome {
        split = " (start-up to the request read \(outcome.startup.map { "\($0)" } ?? "-"), start to the result \(outcome.total), "
            + "API \(outcome.apiMs.map { String(format: "%.0f ms", $0) } ?? "-"))"
    }
    return "\(reply)\nmade on \(place): \(times)generation \(generation)\(split)"
}

// `Varnick --ask <file>` treats the file's text as a spoken request (what follows "Hey Varnick") and prints what each of its
// steps did and took, without speaking (see SpokenCommand). `--restart-after <seconds>` first runs the request's first half and
// cancels it after that long, as more speech does in the app. `--app <name>` reads that app's focused window for a request about
// the screen, and `--draw` also shows the arrow for 8 s (ADR 0019). `--at <ISO 8601 date and time>` asks it at that moment, to tune time
// words on fixed sessions. Request files are personal: keep them out of the repo.
if let i = CommandLine.arguments.firstIndex(of: "--ask"), i + 1 < CommandLine.arguments.count {
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        delegate.makeModel()
        let restartAfter = CommandLine.arguments.firstIndex(of: "--restart-after")
            .flatMap { $0 + 1 < CommandLine.arguments.count ? Double(CommandLine.arguments[$0 + 1]) : nil }
        let app = CommandLine.arguments.firstIndex(of: "--app")
            .flatMap { $0 + 1 < CommandLine.arguments.count ? CommandLine.arguments[$0 + 1] : nil }
        let draw = CommandLine.arguments.contains("--draw")
        var now = Date()
        if let at = CommandLine.arguments.firstIndex(of: "--at") {
            guard at + 1 < CommandLine.arguments.count, let date = ISO8601DateFormatter().date(from: CommandLine.arguments[at + 1]) else {
                print("--at needs an ISO 8601 date and time with its offset, such as 2026-10-14T15:00:00-07:00")
                exit(1)
            }
            now = date
        }
        Task { @MainActor in
            // The login shell is read once, here, as at launch, so it doesn't land in the first request's figure.
            if Settings.shared.activeTextGeneration.runOn == .claude { await delegate.claudeCode.checkLogin() }
            // The project scan and the index built from it, which the app has long done by its first request.
            await delegate.model.projectIndexReady()
            exit(await SpokenCommand.run(file: CommandLine.arguments[i + 1], restartAfter: restartAfter, app: app, draw: draw,
                                         now: now, model: delegate.model))
        }
        RunLoop.main.run()
    }
}

// `Varnick --embed-reference` prints the reference vectors from this Mac's model, and `Varnick --embed-check <address> [model]`
// checks a model server against the shipped ones (see EmbedCommands). Both exit before anything of the app starts.
if CommandLine.arguments.contains("--embed-reference") {
    MainActor.assumeIsolated {
        Task { @MainActor in exit(await EmbedCommands.reference()) }
        RunLoop.main.run()
    }
}
if let i = CommandLine.arguments.firstIndex(of: "--embed-check") {
    MainActor.assumeIsolated {
        Task { @MainActor in exit(await EmbedCommands.check(Array(CommandLine.arguments.dropFirst(i + 1)))) }
        RunLoop.main.run()
    }
}

// `Varnick --rerank-eval <checkpoint> <eval> <reference> [<output>] [--max-diff <bar>]` checks the local relevance model against
// Python's scores (see RerankEval) and exits.
if let i = CommandLine.arguments.firstIndex(of: "--rerank-eval") {
    MainActor.assumeIsolated {
        Task { @MainActor in
            exit(await RerankEval.run(Array(CommandLine.arguments.dropFirst(i + 1))))
        }
        RunLoop.main.run()
    }
}

// `Varnick --search-eval <terms> <output>` scores the app's own search on real search terms (see SearchEval) and exits.
if let i = CommandLine.arguments.firstIndex(of: "--search-eval") {
    DatabaseLocation.refuseCommandLineWithoutDatabase(supportFolder: SupportFolder.url)
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        delegate.makeModel()
        Task { @MainActor in
            exit(await SearchEval.run(Array(CommandLine.arguments.dropFirst(i + 1)), model: delegate.model))
        }
        RunLoop.main.run()
    }
}

// The app's start, in this order (where-it-breaks, One Varnick per account): the log, the move offer, the migration, the lock.
// Every mode above has exited. In Varnick.app, standard output and error go to the log first, so every line below lands there; only
// here, since the relay, the MCP server and the command-line modes above write their reply to standard output. The log lives in
// `~/Library/Logs`, outside the support folder the migration makes.
if ResourceFolder.current.inBundle {
    InstalledApp.redirectOutput(to: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Varnick.log"))
    // A translocated app runs from a temporary path, and one off a disk image from a volume, that are gone at the next launch: offer
    // the move before the peer link or the Phone page can point at either.
    if let executable = Bundle.main.executableURL,
       let situation = MoveToApplications.situation(executablePath: executable.path, bundle: Bundle.main.bundleURL) {
        offerMoveToApplications(situation)
    }
}

// Nothing on this path has read `Settings.shared`, the support folder or the database yet (a mode above only reads the arguments
// before it runs, and the app's own objects are made below). So `FirstLaunchMigration` moves Launchy's data here,
// before the delegate exists and so before `Settings.storeSkipPermissionsIfAbsent` and `PeerLink.refresh`. Short-lived, removed at the rename's Cleanup
// (docs/problems/name-taken-by-another-launcher/options/01-rename-on-one-branch-and-let-varnick-move-its-own-data.md).
if let failure = AppStartMigration.run() {
    stopStart(failure)
}

// One Varnick per account. After the migration above, which makes the support folder by moving Launchy's: taken earlier, this
// would create `…/Varnick` first and make that step skip. Once the rename's Cleanup removes the migration, this becomes the
// first step. The relay, the MCP server and the command-line modes have exited by here, so they never take it.
if let refusal = AccountLock.refusal(AccountLock.acquire(
    in: SupportFolder.url, pid: getpid(),
    executable: Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? CommandLine.arguments[0])) {
    stopStart(refusal)
}

MainActor.assumeIsolated {
    let app = VarnickApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    // The app's own copy of the custom-apps skill, linked for Claude Code as `make skill-link` does for a checkout. The tasks skill, which an earlier
    // build linked the same way, is gone: its link into an app's copy is removed, so Claude Code isn't left a skill that points nowhere.
    if ResourceFolder.current.inBundle {
        let skills = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/skills", isDirectory: true)
        InstalledApp.unlinkRetiredSkill("tasks", in: skills)
        for name in ["custom-apps"] {
            let skill = ResourceFolder.current.folder.appendingPathComponent("skills/\(name)", isDirectory: true)
            guard FileManager.default.fileExists(atPath: skill.path) else { continue }
            let outcome = InstalledApp.linkSkill(name, in: skills, to: skill)
            if case .failed(let reason) = outcome { NSLog("Varnick: the \(name) skill link failed: \(reason)") }
        }
    }
    app.setActivationPolicy(.accessory) // no Dock icon
    app.run()
}
