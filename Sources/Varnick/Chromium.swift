import AppKit
import CoreServices
import Darwin
import VarnickPeer

// Page panes: zebkit (Chromium 157 as a library, LGPL-2.1) drawn in the pane's own NSView, with CDP served on
// 127.0.0.1 on demand so a session can drive the page the user sees (`pane_read` serves it and gives the address). The framework is loaded with dlopen the first time a
// page pane on screen wants it, between runs of the main run loop (`RunLoopGate`): Varnick runs without it (its pages then say so, `unavailableNote`),
// `--mcp` never maps it, and its 152 MB stays out of a Mac that never shows a page.

/// The one engine of this process: zebkit starts once per process and never again after it stops, so every page pane shares it, its profile
/// and its CDP endpoint, when it is served (each pane is a target of its own).
@MainActor
enum ChromiumEngine {
    /// `Zebkit.framework`: in a bundle's Contents/Frameworks, else beside the binary (`make build` puts it there); nowhere else is looked at
    /// (ADR 0048, "Where the framework sits").
    static var frameworkURL: URL {
        ResourceFolder.current.frameworks.appendingPathComponent("Zebkit.framework", isDirectory: true)
    }

    static var isInstalled: Bool {
        FileManager.default.fileExists(atPath: frameworkURL.appendingPathComponent("Zebkit").path)
    }

    /// A default the user writes to keep the engine from starting, the way out of a start that crashes every launch; read at each ask, never written by
    /// Varnick. The guide ("Pages") has the commands.
    nonisolated static let offKey = "chromiumOff"
    static var isOff: Bool { UserDefaults.standard.bool(forKey: offKey) }

    /// Cookies, storage and cache of every Chromium pane: Varnick's own, apart from any browser of the user's.
    static var profileURL: URL { SupportFolder.url.appendingPathComponent("chromium-profile", isDirectory: true) }

    enum State {
        case notStarted
        case running(Zebkit)
        case failed(String)
    }
    private(set) static var state = State.notStarted

    /// What a page finds when it wants the engine.
    enum Availability {
        case running(Zebkit)
        case starting
        case unavailable(String)
    }
    /// Panes waiting for the start to settle, told when it has, whether it worked or not.
    private static var waiters: [@MainActor () -> Void] = []

    /// The engine for a page that wants it now. Not running yet, it is started at the next dispatch between runs of the main run loop,
    /// the one place it can start (ADR 0048), and `whenSettled` is called once it has, or failed, so the page asks again.
    static func engine(whenSettled: @escaping @MainActor () -> Void) -> Availability {
        if ChromiumLogins.holdPage(whenSettled) { return .starting }
        switch state {
        case .running(let kit): return .running(kit)
        case .failed: return .unavailable(failedNote)
        case .notStarted:
            if let note = unavailableNote { return .unavailable(note) }
            waiters.append(whenSettled)
            // A start already waiting or under way takes no second request.
            RunLoopGate.whenBetweenRuns { start() }
            return .starting
        }
    }

    /// What a pane says once the start failed: the reason is in the log, and nothing starts the engine again in this process.
    static let failedNote = "Chromium didn't start in this Varnick, and it can't start again until Varnick is restarted. The log says why it failed."
    /// There is no fallback: a page pane that can't have Chromium says why and what to do (its Reload asks again, `ClaudeSession.reload`), and `pane_read` and
    /// `pane_open` tell a session the same, from here.
    static let missingNote = "Chromium isn't in this Varnick (Zebkit.framework is missing), and pages need it. Use a build that has it: make build fetches it, and make app puts it in the app."
    static var offNote: String {
        "Chromium is turned off in this Varnick (the \(offKey) setting), so pages can't be shown. Delete it with defaults delete \(Bundle.main.bundleIdentifier ?? "com.zabaca.varnick") \(offKey), then press Reload."
    }

    /// What a session is told when there is no page to show or drive, from `unavailableNote`: the one text `pane_read` and `pane_open` use.
    static var sessionNote: String? {
        unavailableNote.map { "There is no page to show or drive, and the pane tells the user: \($0)" }
    }

    /// Why a page can't be made now or later, nil while it can: the framework isn't in this Varnick (nothing to be done short of another build), the engine failed
    /// (final for the process), or the user turned it off. A running engine is never unavailable.
    static var unavailableNote: String? {
        switch state {
        case .running: return nil
        case .failed: return failedNote
        case .notStarted: return !isInstalled ? missingNote : isOff ? offNote : nil
        }
    }

    private static var isStarting = false

    /// Only ever called by `RunLoopGate`, which calls it between runs of the main run loop.
    private static func start() {
        // The engine's init may run the loop and dispatch events, the gate's among them: a start inside a start would load the engine twice.
        guard case .notStarted = state, !isStarting else { return }
        isStarting = true
        defer {
            isStarting = false
            tellWaiters()
            // Panes showing why they had no page (the off default was deleted, and one pane's Reload started the engine) ask again.
            ChromiumPage.askAgainWhereNoteShown()
        }
        do {
            let kit = try Zebkit(framework: frameworkURL)
            ChromiumLogins.beginReading()
            try FileManager.default.createDirectory(at: profileURL, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            // Made before the engine can call `wake`, which it does from its threads during init.
            _ = ChromiumPump.shared
            _ = kit.setWakeup(wake, nil)
            // Chromium's switches are read from argv; Varnick's (such as --mcp) mean nothing to it, so it gets the executable's path and `ScreenReader.pageAccessibilitySwitches`.
            let settings = try String(data: JSONSerialization.data(withJSONObject: [
                "profileDirectory": profileURL.path, "headless": false,
                // Chromium's log would go to stderr, which is Varnick's log, and it carries addresses.
                "logging": ["destination": "none"],
                // A page takes the system's light or dark.
                "appearance": ["follow": true],
            ] as [String: Any]), encoding: .utf8)!
            let arguments = [CommandLine.arguments.first ?? "Varnick"] + ScreenReader.pageAccessibilitySwitches + EnginePipe.shared.engineSwitches
            var argv: [UnsafeMutablePointer<CChar>?] = arguments.map { strdup($0) } + [nil]
            var error: UnsafeMutablePointer<CChar>?
            let status = argv.withUnsafeMutableBufferPointer { kit.initWithSettings(Int32(arguments.count), $0.baseAddress, settings, &error) }
            guard status == 0 else { throw ChromiumFailure("the engine didn't start: " + kit.take(error, or: "code \(status)")) }
            state = .running(kit)
            EnginePipe.shared.startReading()
            NSLog("Varnick: Chromium \(String(cString: kit.engineVersion())) started, no CDP is served until a session reads a Chromium pane"
                + (ScreenReader.pageAccessibilitySwitches.isEmpty ? "" : ", page accessibility asked for"))
            ChromiumPump.shared.wake(afterMilliseconds: 0)
            ChromiumSessionLogins.begin(kit)
            // Must stay the last statement of the `do`: it sets the page hold, and `abandon()` below releases nothing, so a line that throws after it would
            // strand every held page.
            ChromiumLogins.carry(kit)
        } catch {
            ChromiumLogins.abandon()
            let reason = (error as? ChromiumFailure)?.reason ?? error.localizedDescription
            NSLog("Varnick: Chromium: \(reason)")
            state = .failed(reason)
        }
    }

    /// Tells the waiting pages, except those the copy of WebKit's logins holds back until it ends (`ChromiumLogins`).
    private static func tellWaiters() {
        let told = waiters
        waiters = []
        for waiter in told where !ChromiumLogins.holdPage(waiter) { waiter() }
    }

    // MARK: CDP on demand (ADR 0048)

    /// The port CDP is served on now, nil while it isn't. It has no password, so it is served only while a session keeps reading a Chromium pane.
    private(set) static var cdpPort: UInt32?
    /// The port last served, asked for again at the next serve so an address a session saved works again when the port is free.
    private static var lastCDPPort: UInt32 = 0
    private static var cdpTimer: Timer?
    /// When CDP stops for want of a read: wall-clock time, since a timer's clock may stand still while the Mac sleeps.
    private static var cdpDeadline = Date.distantPast
    private static var wakeObserver: NSObjectProtocol?
    /// Chromium pages that have a view in the engine: CDP stops when the last one closes. Changed only by `ChromiumPage.holdView`.
    private static var livePages = 0

    /// A hidden default that shortens the idle time for a hand check, in seconds; none is set normally, and the check ends by deleting it.
    nonisolated static let cdpIdleKey = "chromiumCDPIdleSeconds"

    /// How long after the last read CDP stops: 30 minutes, or the hidden default's, from 1 s to 30 minutes.
    nonisolated static var cdpIdle: TimeInterval {
        let shortened = UserDefaults.standard.double(forKey: cdpIdleKey)
        return shortened > 0 ? max(1, min(shortened, 30 * 60)) : 30 * 60
    }

    /// When the endpoint stops, in the words every text a session is told uses (ADR 0048).
    nonisolated static var cdpStopText: String {
        "it stops \(cdpIdleText) after the last pane_read of a Chromium pane or when the last Chromium page closes, so read again to keep it, and a socket to it closes with code 1006 when it stops"
    }

    /// `cdpIdle` in words, for what a session is told.
    nonisolated static var cdpIdleText: String {
        let seconds = Int(cdpIdle.rounded())
        if seconds % 60 == 0 { return seconds == 60 ? "1 minute" : "\(seconds / 60) minutes" }
        return seconds == 1 ? "1 second" : "\(seconds) seconds"
    }

    /// Serves CDP, or keeps serving it, for a session's read of a page, and starts the idle time over. `zebkit_cdp_listen` is never called inside a
    /// pump (the read can run in a pump's wait, and it was only measured outside one): there it is made after the pump and the read answers then.
    /// Throws when the engine isn't running, no page is open or it can't listen.
    static func serveCDP() async throws -> UInt32 {
        guard cdpPort == nil, VarnickApplication.isPumping else { return try serveNow() }
        return try await withCheckedThrowingContinuation { answer in
            ChromiumPump.shared.afterPump { answer.resume(with: Result { try serveNow() }) }
        }
    }

    private static func serveNow() throws -> UInt32 {
        guard case .running(let kit) = state else { throw ChromiumFailure("the engine isn't running") }
        // A page that closed while the read waited leaves nothing to drive.
        guard livePages > 0 else { throw ChromiumFailure("no Chromium page is open") }
        let port: UInt32
        if let serving = cdpPort {
            port = serving
        } else {
            var error: UnsafeMutablePointer<CChar>?
            var listening = lastCDPPort > 0 ? kit.cdpListen(nil, lastCDPPort, &error) : 0
            if listening == 0 {
                // The earlier port is taken, or this is the first serve: one the system chooses.
                _ = kit.take(error, or: "")
                error = nil
                listening = kit.cdpListen(nil, 0, &error)
            }
            guard listening > 0 else { throw ChromiumFailure("CDP didn't start: " + kit.take(error, or: "no port")) }
            port = listening
            cdpPort = port
            lastCDPPort = port
            NSLog("Varnick: Chromium CDP serving on 127.0.0.1:\(port)")
            wakeObserver = wakeObserver ?? NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ChromiumPump.shared.afterPump { stopIfIdle() } }
            }
        }
        cdpDeadline = Date().addingTimeInterval(cdpIdle)
        armTimer()
        DownloadWatch.ensure(port: port)
        return port
    }

    /// One timer, set for the deadline; when it fires the deadline decides (`stopIfIdle`), after the pump and not if a read has set a new timer since.
    private static func armTimer() {
        cdpTimer?.invalidate()
        let timer = Timer(fire: cdpDeadline, interval: 0, repeats: false) { fired in
            MainActor.assumeIsolated { ChromiumPump.shared.afterPump { if cdpTimer === fired { stopIfIdle() } } }
        }
        RunLoop.main.add(timer, forMode: .common)
        cdpTimer = timer
    }

    /// Stops CDP when no read has come since the idle time ago (from the timer, and at wake from sleep); otherwise waits for the deadline again.
    private static func stopIfIdle() {
        guard cdpPort != nil else { return }
        if Date() >= cdpDeadline { stopCDP("no read for \(cdpIdleText)") } else { armTimer() }
    }

    /// Stops serving, which closes every client's socket (code 1006).
    private static func stopCDP(_ reason: String) {
        cdpTimer?.invalidate()
        cdpTimer = nil
        guard case .running(let kit) = state, let port = cdpPort else { return }
        DownloadWatch.stop()
        kit.cdpStop()
        cdpPort = nil
        NSLog("Varnick: Chromium CDP stopped on port \(port): \(reason)")
    }

    /// A page gained or lost its view in the engine; the last one going stops CDP.
    fileprivate static func pageViewChanged(by delta: Int) {
        guard livePages + delta >= 0 else { return NSLog("Varnick: Chromium page count would go below 0; ignored") }
        livePages += delta
        guard livePages == 0, cdpPort != nil else { return }
        ChromiumPump.shared.afterPump { if livePages == 0 { stopCDP("the last Chromium page closed") } }
    }

    /// At quit: closes the views and ends the helpers. A SIGTERM (a restart) skips it, and the helpers end with their parent.
    static func shutdown() {
        guard case .running(let kit) = state else { return }
        ChromiumSessionLogins.snapshotAtQuit(kit)
        stopCDP("Varnick quit")
        ChromiumPage.discardReservedFiles()
        _ = kit.shutdown()
        state = .failed("the engine stopped")
    }
}

struct ChromiumFailure: Error {
    let reason: String
    init(_ reason: String) { self.reason = reason }
}

/// The engine's wakeup, from any of its threads, including during init: it only moves the pump timer earlier.
private func wake(_ delay: Int64, _ data: UnsafeMutableRawPointer?) {
    ChromiumPump.shared.wake(afterMilliseconds: delay)
}

/// The one place the engine is pumped: a timer at the earliest deadline it asked for (zebkit.h, `zebkit_set_wakeup`). Never pump from a
/// main-queue block: the pump's own event loop holds the main queue there, where the panes' work arrives (ADR 0048).
final class ChromiumPump: @unchecked Sendable {
    static let shared = ChromiumPump()
    private let lock = NSLock()
    /// When the engine next wants a pump, `.infinity` when it has asked for none. Under `lock`, and never set while the timer is parked.
    private var deadline = Double.infinity
    private var timer: CFRunLoopTimer!

    private init() {
        // Repeating, with an interval that never comes, so a fire leaves it valid for the next deadline.
        timer = CFRunLoopTimerCreateWithHandler(nil, .greatestFiniteMagnitude, 1e10, 0, 0) { [unowned self] _ in
            MainActor.assumeIsolated { self.fire() }
        }
        CFRunLoopAddTimer(CFRunLoopGetMain(), timer, .commonModes)
    }

    /// From any thread. A later deadline never postpones an earlier one.
    func wake(afterMilliseconds delay: Int64) {
        let time = CFAbsoluteTimeGetCurrent() + Double(max(0, delay)) / 1000
        lock.lock()
        defer { lock.unlock() }
        guard time < deadline else { return }
        deadline = time
        CFRunLoopTimerSetNextFireDate(timer, time)
    }

    /// Work an engine callback asked for that may run a loop of its own (a menu), in order, and whether a timer for it is set.
    @MainActor private var afterwards: [@MainActor () -> Void] = []
    @MainActor private var afterwardsScheduled = false

    /// Runs `job` once the pump under way has returned, from a timer of its own: a main-queue block would run inside the pump's wait, and the
    /// pump's own timer doesn't fire again while the job runs a loop (ADR 0048).
    @MainActor func afterPump(_ job: @escaping @MainActor () -> Void) {
        afterwards.append(job)
        guard !afterwardsScheduled else { return }
        afterwardsScheduled = true
        scheduleAfterwards()
    }

    @MainActor private func scheduleAfterwards() {
        // One-shot: it is invalidated once it has fired.
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + 0.001, 0, 0, 0) { [unowned self] _ in
            MainActor.assumeIsolated {
                // This timer fires in the loop of a pump's wait too: the job waits for the pump to return.
                guard !VarnickApplication.isPumping else { return self.scheduleAfterwards() }
                self.afterwardsScheduled = false
                let jobs = self.afterwards
                self.afterwards = []
                for job in jobs { job() }
            }
        }
        CFRunLoopAddTimer(CFRunLoopGetMain(), timer, .commonModes)
    }

    @MainActor private func fire() {
        // Cleared whatever follows: the fire parked the timer, and a deadline left set would turn every later wakeup away.
        lock.lock()
        deadline = .infinity
        lock.unlock()
        // A wakeup from before the engine runs is dropped: `start` asks for a pump once it does.
        guard case .running(let kit) = ChromiumEngine.state else { return }
        let began = CFAbsoluteTimeGetCurrent()
        let pumped = VarnickApplication.pumping { kit.pump() }
        let took = CFAbsoluteTimeGetCurrent() - began
        // Long is the engine's own work, or something run inside its wait that ran a loop of its own; Varnick's input waits meanwhile.
        if took > 0.25 { NSLog("Varnick: Chromium pump took \(Int(took * 1000)) ms") }
        // Refused (inside another pump, or the engine not ready): asked again, since its work is still owed.
        if !pumped { wake(afterMilliseconds: 10) }
    }
}

/// Varnick's application object: it answers the wait the engine makes inside a pump, since AppKit answering it loses any click whose release
/// comes after a pump (ADR 0048), and it dispatches the gate's event that starts the engine. All of its state is the main thread's.
final class VarnickApplication: NSApplication {
    private enum Wait { case none, pumping, waiting, givenUp }
    nonisolated(unsafe) private static var wait = Wait.none
    nonisolated(unsafe) private static var leaveAsked = false
    /// Loops opened inside the wait that ask AppKit for events (a menu, a loop of the engine's own).
    nonisolated(unsafe) private static var nested = 0
    /// Whether the engine has a menu of its own open inside the wait (a `<select>`'s list), counted in `nested` whatever way AppKit tracks it.
    nonisolated(unsafe) private static var engineMenu = false
    /// Set when such a menu opens or closes: the time it was open is the user's, not the wait's.
    nonisolated(unsafe) private static var engineMenuRan = false
    private var handlingSendEvent = false

    /// Whether a pump is under way, in its wait or not: code that runs a loop of its own must not run then.
    static var isPumping: Bool { wait != .none }

    /// Runs one pump, with the engine's wait inside it answered here.
    static func pumping(_ pump: () -> Bool) -> Bool {
        wait = .pumping
        leaveAsked = false
        defer { wait = .none }
        return pump()
    }

    /// How zebkit waits inside a pump: any event, the default mode, no end.
    private static func isEngineWait(_ mask: NSEvent.EventTypeMask, _ expiration: Date?, _ mode: RunLoop.Mode) -> Bool {
        mask == .any && mode == .default && expiration == Date.distantFuture
    }

    /// How zebkit leaves that wait: an application-defined event with nothing in it.
    private static func isEngineLeave(_ event: NSEvent) -> Bool {
        event.type == .applicationDefined && event.subtype.rawValue == 0 && event.data1 == 0 && event.data2 == 0
    }

    override func nextEvent(matching mask: NSEvent.EventTypeMask, until expiration: Date?, inMode mode: RunLoop.Mode, dequeue: Bool) -> NSEvent? {
        guard Thread.isMainThread, Self.wait == .pumping, Self.isEngineWait(mask, expiration, mode) else {
            // Anything run inside the wait asks AppKit as ever.
            let inside = Thread.isMainThread && Self.wait == .waiting
            if inside { Self.nested += 1 }
            defer { if inside { Self.nested -= 1 } }
            return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: dequeue)
        }
        Self.wait = .waiting
        var began = CFAbsoluteTimeGetCurrent()
        while !Self.leaveAsked, CFAbsoluteTimeGetCurrent() - began < 5 {
            CFRunLoopRunInMode(.defaultMode, 1, true)
            if Self.engineMenuRan {
                Self.engineMenuRan = false
                began = CFAbsoluteTimeGetCurrent()
            }
        }
        guard Self.leaveAsked else {
            // An engine that leaves some other way would hold every click and key here for good: AppKit answers the rest of this pump.
            NSLog("Varnick: Chromium's wait wasn't left in 5 s, so AppKit answers it")
            Self.wait = .givenUp
            return super.nextEvent(matching: mask, until: expiration, inMode: mode, dequeue: dequeue)
        }
        Self.wait = .pumping
        Self.leaveAsked = false
        return nil
    }

    /// The gate's own event starts the engine between runs (`RunLoopGate`); every other event goes on to AppKit.
    override func sendEvent(_ event: NSEvent) {
        if RunLoopGate.handle(event) { return }
        // A window beneath the overlay hears no move, enter or cursor update at a point the overlay covers (`SearchOverlayWindow.shields`).
        let dropped = SearchOverlayWindow.shields(event)
        CursorTrace.pointer(event, dropped: dropped)
        CursorTrace.tabPointer(event, dropped: dropped)
        if dropped { return }
        let wasHandling = handlingSendEvent
        handlingSendEvent = true
        defer { handlingSendEvent = wasHandling }
        super.sendEvent(event)
    }

    /// Chromium's `CrAppControlProtocol`, which the engine calls by selector around a menu of its own (a `<select>`'s list). The class
    /// must not declare `CrAppProtocol`: the engine picks how it waits by that conformance (where-it-breaks, Chromium).
    @objc(isHandlingSendEvent) func isHandlingSendEvent() -> Bool { handlingSendEvent }

    /// Only the engine calls this: once as its menu opens and once to put the value back as it closes.
    @objc(setHandlingSendEvent:) func setHandlingSendEvent(_ handling: Bool) {
        handlingSendEvent = handling
        if Self.engineMenu {
            Self.engineMenu = false
            Self.nested -= 1
        } else if handling, Self.wait == .waiting {
            Self.engineMenu = true
            Self.nested += 1
        } else {
            return
        }
        Self.engineMenuRan = true
    }

    override func postEvent(_ event: NSEvent, atStart: Bool) {
        guard Thread.isMainThread, Self.wait == .pumping || Self.wait == .waiting, Self.isEngineLeave(event) else {
            return super.postEvent(event, atStart: atStart)
        }
        Self.leaveAsked = true
        // A loop inside the wait is in AppKit's queue, and may be the one this event is for: it gets the event, and the wait ends early at worst.
        if Self.nested > 0 { return super.postEvent(event, atStart: atStart) }
        CFRunLoopStop(CFRunLoopGetMain())
    }
}

/// zebkit's C functions, looked up in the framework (include/zebkit/zebkit.h and hooks.h of the pinned package have what each does).
struct Zebkit {
    typealias View = OpaquePointer
    typealias ErrorOut = UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    typealias WakeupFunc = @convention(c) (Int64, UnsafeMutableRawPointer?) -> Void
    typealias LoadFunc = @convention(c) (View?, Int32, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    typealias TitleFunc = @convention(c) (View?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    typealias ViewFunc = @convention(c) (View?, UnsafeMutableRawPointer?) -> Void
    /// Gets the `zebkit_dialog`, whose fields are read at their offsets (`PageDialogRequest`, `ChromiumPage.connect`).
    typealias DialogFunc = @convention(c) (View?, UnsafeRawPointer?, UnsafeMutableRawPointer?) -> Void
    /// A dialog that closed, however it was answered: the view, its id, whether accepted, a prompt's text and the data.
    typealias DialogClosedFunc = @convention(c) (View?, UInt64, Bool, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    typealias WindowFunc = @convention(c) (View?, View?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    /// A command's result as JSON, or an error, both the engine's for the call.
    typealias AutomationFunc = @convention(c) (View?, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    typealias DownloadFunc = @convention(c) (View?, OpaquePointer?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    /// A navigation stage: the view, the request to answer, its JSON (borrowed) and the data.
    typealias NavigationFunc = @convention(c) (View?, OpaquePointer?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    /// A script's value as JSON, or its error: the view, the value, the error and the data.
    typealias ResultFunc = @convention(c) (View?, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void
    /// A download's progress and a context menu's request, each as JSON; a chosen menu item's id has this shape too.
    typealias JSONFunc = @convention(c) (View?, UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void

    static let loadCommitted: Int32 = 1
    static let loadFinished: Int32 = 2
    static let loadFailed: Int32 = 3
    static let beforeUnloadDialog: Int32 = 3
    static let downloadSave: Int32 = 0
    static let downloadCancel: Int32 = 1
    static let fullscreenDeny: Int32 = 1
    static let navigationContinue: Int32 = 0
    static let navigationCancel: Int32 = 1

    let engineVersion: @convention(c) () -> UnsafePointer<CChar>
    let free: @convention(c) (UnsafeMutableRawPointer?) -> Void
    let setWakeup: @convention(c) (WakeupFunc?, UnsafeMutableRawPointer?) -> Bool
    let initWithSettings: @convention(c) (Int32, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?, UnsafePointer<CChar>?, ErrorOut) -> Int32
    let pump: @convention(c) () -> Bool
    let shutdown: @convention(c) () -> Bool
    let cdpListen: @convention(c) (UnsafePointer<CChar>?, UInt32, ErrorOut) -> UInt32
    let cdpStop: @convention(c) () -> Void
    let viewNew: @convention(c) (UnsafePointer<CChar>?, Int32, Int32) -> View?
    let attachNative: @convention(c) (View, UInt, Int32, Int32, Int32, Int32, ErrorOut) -> Bool
    let setBounds: @convention(c) (View, Int32, Int32, Int32, Int32) -> Void
    let loadURL: @convention(c) (View, UnsafePointer<CChar>) -> Void
    let reload: @convention(c) (View) -> Void
    let stop: @convention(c) (View) -> Void
    let goBack: @convention(c) (View) -> Void
    let goForward: @convention(c) (View) -> Void
    let isLoading: @convention(c) (View) -> Bool
    let focus: @convention(c) (View) -> Void
    let close: @convention(c) (View) -> Void
    let targetID: @convention(c) (View) -> UnsafeMutablePointer<CChar>?
    let setFullscreenPolicy: @convention(c) (View, Int32) -> Bool
    let getURL: @convention(c) (View) -> UnsafeMutablePointer<CChar>?
    let onLoad: @convention(c) (View, LoadFunc?, UnsafeMutableRawPointer?) -> Void
    let onTitle: @convention(c) (View, TitleFunc?, UnsafeMutableRawPointer?) -> Void
    let onClose: @convention(c) (View, ViewFunc?, UnsafeMutableRawPointer?) -> Void
    let onDialog: @convention(c) (View, DialogFunc?, UnsafeMutableRawPointer?) -> Void
    let dialogRespond: @convention(c) (View, UInt64, Bool, UnsafePointer<CChar>?) -> Bool
    let onDialogClosed: @convention(c) (View, DialogClosedFunc?, UnsafeMutableRawPointer?) -> Void
    let onWindowOpen: @convention(c) (View, WindowFunc?, UnsafeMutableRawPointer?) -> Void
    let onDownload: @convention(c) (View, DownloadFunc?, UnsafeMutableRawPointer?) -> Void
    let downloadRespond: @convention(c) (OpaquePointer, Int32, UnsafePointer<CChar>?, ErrorOut) -> Bool
    let onDownloadProgress: @convention(c) (View, JSONFunc?, UnsafeMutableRawPointer?) -> Void
    let cancelDownload: @convention(c) (View, UnsafePointer<CChar>) -> Bool
    let onContextMenu: @convention(c) (View, JSONFunc?, UnsafeMutableRawPointer?) -> Void
    let runContextMenu: @convention(c) (View, UInt64, UnsafePointer<CChar>, ErrorOut) -> Bool
    /// `zebkit_automation_call`: a Playwright command run in-process; a nil view takes the engine's `BrowserContext.*` commands (`ChromiumLogins`).
    let onNavigation: @convention(c) (View, NavigationFunc?, UnsafeMutableRawPointer?) -> Void
    let navigationRespond: @convention(c) (OpaquePointer, Int32, UnsafePointer<CChar>?, ErrorOut) -> Bool
    let automationCall: @convention(c) (View?, UnsafePointer<CChar>, UnsafePointer<CChar>?, AutomationFunc?, UnsafeMutableRawPointer?) -> Void
    /// `zebkit_view_evaluate`: runs a script in the page's main frame; the result function may be nil. It counts as the user's click (CDP's
    /// `Runtime.evaluate` with `userGesture`): the page may then open windows, and replace an address still on its way.
    let evaluate: @convention(c) (View, UnsafePointer<CChar>, ResultFunc?, UnsafeMutableRawPointer?) -> Void

    init(framework: URL) throws {
        let binary = framework.appendingPathComponent("Zebkit").path
        guard let handle = dlopen(binary, RTLD_NOW | RTLD_LOCAL) else {
            throw ChromiumFailure("couldn't load \(binary): " + (dlerror().map { String(cString: $0) } ?? "unknown error"))
        }
        func symbol<T>(_ name: String) throws -> T {
            guard let address = dlsym(handle, name) else { throw ChromiumFailure("\(name) is missing from the framework") }
            return unsafeBitCast(address, to: T.self)
        }
        engineVersion = try symbol("zebkit_engine_version")
        free = try symbol("zebkit_free")
        setWakeup = try symbol("zebkit_set_wakeup")
        initWithSettings = try symbol("zebkit_init_with_settings")
        pump = try symbol("zebkit_pump")
        shutdown = try symbol("zebkit_shutdown")
        cdpListen = try symbol("zebkit_cdp_listen")
        cdpStop = try symbol("zebkit_cdp_stop")
        viewNew = try symbol("zebkit_view_new")
        attachNative = try symbol("zebkit_view_attach_native")
        setBounds = try symbol("zebkit_view_set_bounds")
        loadURL = try symbol("zebkit_view_load_url")
        reload = try symbol("zebkit_view_reload")
        stop = try symbol("zebkit_view_stop")
        goBack = try symbol("zebkit_view_go_back")
        goForward = try symbol("zebkit_view_go_forward")
        isLoading = try symbol("zebkit_view_is_loading")
        focus = try symbol("zebkit_view_focus")
        close = try symbol("zebkit_view_close")
        targetID = try symbol("zebkit_view_get_target_id")
        getURL = try symbol("zebkit_view_get_url")
        setFullscreenPolicy = try symbol("zebkit_view_set_fullscreen_policy")
        onLoad = try symbol("zebkit_view_on_load")
        onTitle = try symbol("zebkit_view_on_title")
        onClose = try symbol("zebkit_view_on_close")
        onDialog = try symbol("zebkit_view_on_dialog")
        dialogRespond = try symbol("zebkit_view_dialog_respond")
        onDialogClosed = try symbol("zebkit_view_on_dialog_closed")
        onWindowOpen = try symbol("zebkit_view_on_window_open")
        onDownload = try symbol("zebkit_view_on_download")
        downloadRespond = try symbol("zebkit_download_respond")
        onDownloadProgress = try symbol("zebkit_view_on_download_progress")
        cancelDownload = try symbol("zebkit_view_cancel_download")
        onContextMenu = try symbol("zebkit_view_on_context_menu")
        runContextMenu = try symbol("zebkit_view_context_menu_run")
        onNavigation = try symbol("zebkit_view_on_navigation")
        navigationRespond = try symbol("zebkit_navigation_respond")
        automationCall = try symbol("zebkit_automation_call")
        evaluate = try symbol("zebkit_view_evaluate")
    }

    /// An error string the engine returned, freed, or `fallback` when there was none.
    func take(_ error: UnsafeMutablePointer<CChar>?, or fallback: String) -> String {
        guard let error else { return fallback }
        defer { free(error) }
        return String(cString: error)
    }
}

/// A download of a Chromium page as its pane's note says it (`ClaudeSession.downloads`), by the engine's id: under way, then saved or not.
struct PageDownload: Identifiable {
    enum Stage { case started, receiving, ended }
    let id: String
    let stage: Stage
    let line: String
    /// How much has come, from 0 to 1, while under way and the size is known.
    var fraction: Double?
    /// The saved file, which Show in Finder reveals.
    var file: URL?
    /// Stops it, while it is under way and its page is there to stop it.
    var cancel: (() -> Void)?
}

/// A page pane's content: zebkit's page, attached as a subview of this view so it moves, hides and leaves with it, made
/// the first time this view is in a window with a size. What the page asks of its pane is answered here, never by the engine's windows (ADR 0048).
@MainActor
final class ChromiumPage: NSView {
    private var view: Zebkit.View?

    /// The one place `view` is set (no `didSet`: Swift skips it inside an initializer): a page gained or lost is counted, since the last one closing stops CDP,
    /// and the address is watched while there is a page.
    private func holdView(_ new: Zebkit.View?) {
        if (view == nil) != (new == nil) {
            ChromiumEngine.pageViewChanged(by: new == nil ? -1 : 1)
            if new == nil { Self.live.remove(self) } else { Self.live.add(self) }
            addressTimer?.invalidate()
            addressTimer = new == nil ? nil : Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated { if let self { self.checkAddress() } else { timer.invalidate() } }
            }
        }
        view = new
    }
    /// Pages that have a view in the engine: what a download the watcher hears of (`DownloadWatch`) is routed among, by the page's CDP target.
    static let live = NSHashTable<ChromiumPage>.weakObjects()
    /// The address last reported by a load or seen by `checkAddress`.
    private var seenAddress = ""
    private var addressTimer: Timer?

    /// A same-document address change (a route, a `#`) reaches no load or navigation callback, so the address is read once a second (never inside a pump),
    /// acted on only when it changes to an http or https one. `zebkit_automation_on_event`'s "Frame.navigated" may replace this: untried (ADR 0048).
    private func checkAddress() {
        guard !closed, !VarnickApplication.isPumping, let kit, let view else { return }
        if isShared || parked != nil { settleHolder() }
        forgetEndedLoad()
        guard let raw = kit.getURL(view) else { return }
        defer { kit.free(raw) }
        let text = String(cString: raw)
        guard text != seenAddress else { return }
        seenAddress = text
        // A change with nothing loading is inside the document showing: a `#` of it is a jump from here on.
        if !kit.isLoading(view) { committed = text }
        guard text != wanted, text.hasPrefix("http://") || text.hasPrefix("https://") else { return }
        wanted = text
        onURL(text)
    }
    private var kit: Zebkit?

    // MARK: Shared with another machine (ADR 0064)

    /// Another machine is watching this page (`SharedPage`). The engine draws a page only in a window that would be seen, so while this pane isn't on
    /// screen the engine's view is put in a window of the pane's own that is never ordered front, which Chromium counts as shown; it comes back when the
    /// pane does. A page not made yet is made there.
    var isShared = false {
        didSet {
            guard isShared != oldValue else { return }
            settleHolder()
            if isShared { makePage() }
        }
    }
    /// The never-shown window, while the engine's view is in it.
    private var parked: NSWindow?
    /// The size a page made or parked off screen gets when the pane has none of its own.
    private static let unshownSize = NSSize(width: 1200, height: 800)

    /// The size the engine's view has, here or in the window it is parked in.
    var viewSize: NSSize { (parked?.contentView ?? self).bounds.size }
    /// How often this pane has changed size, one changed and changed back included.
    private(set) var resizes = 0

    /// Whether the user can see this pane now: a window ordered out, covered or on a sleeping display shows nothing.
    var isSeen: Bool { window.map { $0.isVisible && $0.occlusionState.contains(.visible) } ?? false }

    /// A window that is never ordered front, holding one view of its own.
    private func makeParking() -> NSWindow {
        let size = bounds.width >= 1 && bounds.height >= 1 ? bounds.size : Self.unshownSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSView(frame: NSRect(origin: .zero, size: size))
        return window
    }

    /// Where the engine's view belongs now.
    private var wantsParking: Bool { isShared && !isSeen }

    /// Moves the engine's view between this view and the parking window as `wantsParking` says. Also asked once a second while shared, since covering
    /// a window and a sleeping display tell nothing of this view.
    func settleHolder() {
        guard let kit, let view, !closed, wantsParking != (parked != nil) else { return }
        // Attaching runs inside the engine, which an engine callback under way must not be asked to do.
        guard !VarnickApplication.isPumping else { return ChromiumPump.shared.afterPump { [weak self] in self?.settleHolder() } }
        let parking = wantsParking ? makeParking() : nil
        let holder: NSView = parking?.contentView ?? self
        let size = holder.bounds.size
        guard size.width >= 1, size.height >= 1 else { return }
        var error: UnsafeMutablePointer<CChar>?
        let move = {
            kit.attachNative(view, UInt(bitPattern: Unmanaged.passUnretained(holder).toOpaque()), 0, 0, Int32(size.width), Int32(size.height), &error)
        }
        // The keyboard stays where it is, whatever attaching does with it (`TabWindow.stayingOpen`).
        guard (window as? TabWindow).map({ $0.stayingOpen(move) }) ?? move() else {
            return NSLog("Varnick: Chromium couldn't move a shared page's view: " + kit.take(error, or: "no reason given"))
        }
        parked = parking
        ChromiumPump.shared.wake(afterMilliseconds: 0)
    }

    /// Where the engine's page is, by the engine's own word: the last document committed. `address` and the pane's record move only for http and
    /// https, so a Back to a file shows there. Nil before the page has a document.
    var committedAddress: String? {
        guard let kit, let view, !closed, let raw = kit.getURL(view) else { return nil }
        defer { kit.free(raw) }
        let text = String(cString: raw)
        return text.isEmpty ? nil : text
    }

    /// Folders of files another machine sent for this page to upload (`SharedPage`). They go when the page moves to another document or closes, not
    /// before: a form reads its files as it is sent.
    var uploads: [URL] = []
    private func dropUploads() {
        for folder in uploads { try? FileManager.default.removeItem(at: folder) }
        uploads = []
    }

    /// Back, forward and reload as another machine asked for them: what the pane's own menu does (`menuChose`).
    func travel(back: Bool) {
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, let kit = self.kit, let view = self.view else { return }
            self.travelling = true
            back ? kit.goBack(view) : kit.goForward(view)
            ChromiumPump.shared.wake(afterMilliseconds: 0)
        }
    }

    /// Select all, undo or redo while the page has the keyboard, for a pane that takes them itself (a shared page's); true when taken.
    var onEditKey: (String) -> Bool = { _ in false }
    private static var asked: [Int: @MainActor (String?) -> Void] = [:]
    private static var lastAsked = 0

    /// Runs `script` in the page and gives its value as JSON, nil for none. It counts as the user's click, so it is for a page of Varnick's own.
    func ask(_ script: String, _ done: @escaping @MainActor (String?) -> Void) {
        Self.lastAsked += 1
        let number = Self.lastAsked
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, let kit = self.kit, let view = self.view, !self.closed else { return }
            Self.asked[number] = done
            script.withCString { source in
                kit.evaluate(view, source, { _, json, _, data in
                    let number = Int(bitPattern: data), value = json.map { String(cString: $0) }
                    MainActor.assumeIsolated { ChromiumPage.asked.removeValue(forKey: number)?(value) }
                }, UnsafeMutableRawPointer(bitPattern: number))
            }
            ChromiumPump.shared.wake(afterMilliseconds: 0)
        }
    }

    /// The page to load once the view is made, or the last one asked for.
    private var wanted: String?
    /// The address the page is to be on its way to, while a load of it waits on the question or the engine is at it (`forgetEndedLoad`), and the
    /// one of the last document that committed: a Reload is of the first when there is one, else of the page showing.
    private var asked: String?
    private var committed = ""
    private var closed = false
    private var pageQueued = false
    private var waitingForEngine = false
    /// Downloads this page answered that haven't ended, by the engine's id: the empty file reserved for each in Downloads.
    private var saving: [String: URL] = [:]
    /// The downloads a CDP client took that this page has been told of, by their guid.
    private var watched: Set<String> = []
    /// When each download's progress was last told, so a note changes at most twice a second (the engine reports every bytes received).
    private var progressTold: [String: Date] = [:]
    private var showingMenu = false
    /// The items of the menu asked for last, as the engine gave them.
    private var menuItems: [[String: Any]] = []
    /// What the pane shows in place of the page, when it has none it can make: for `pane_read` too.
    var problem: String? { note.isHidden ? nil : note.stringValue }
    /// The committed address and the title, as the page changes them.
    var onURL: (String) -> Void = { _ in }
    var onTitle: (String) -> Void = { _ in }
    private(set) var title = ""
    /// Whose the title is. A page with no `<title>` tells none, so one that loads after the engine's error page would keep "Error": the title
    /// goes only then (`awaited` at the finish), since a reload or Back tells none for a title the history entry already has.
    private enum TitleSource {
        /// A page's own, or none yet.
        case page
        /// A load failed, which a download and a navigation cut off report too: a title told now is the error page's.
        case failed
        case errorPage
        /// The page that committed after the error page has told no title yet.
        case awaited
    }
    private var titleSource = TitleSource.page
    var address: String { wanted ?? "" }
    /// A window this page opened (`target=_blank`, `window.open`, a sign-in popup), made into a page of its own for a pane to show.
    var onPageWindow: (ChromiumPage) -> Void = { $0.close() }
    /// Set on a page made for such a window: when the site closes it (`window.close()`), its pane goes with it.
    var onClosedItself: (() -> Void)?
    /// A download started, came on, or ended, for the pane to say.
    var onDownload: (PageDownload) -> Void = { _ in }
    /// What the pane needs of the load events for its card (`LoadFailure.Watch`): a document of an http or https address committed or finished, a load
    /// failed or stopped (with its address), and a main-frame navigation stage (its JSON).
    var onNewPage: () -> Void = {}
    var onLoaded: () -> Void = {}
    var onLoadFailed: (String) -> Void = { _ in }
    var onNavigation: (String) -> Void = { _ in }
    /// Why there is no page (the engine starting, missing, off or failed, and what to do), shown in place of it. It wraps and can be selected, for the command it may give.
    private let note = NSTextField(wrappingLabelWithString: "")
    /// The pane's own card over the engine's error page (`ClaudeSession`'s load failure), a sibling of the engine's view. Unverified that it draws above it.
    private let card = NSView()
    private let cardLabel = NSTextField(wrappingLabelWithString: "")
    /// What the card says now, nil while it is hidden.
    var cardText: String? { card.isHidden ? nil : cardLabel.stringValue }
    /// The page's dialogs still waiting for an answer, oldest first, and the one drawn. A page waits on its dialog, so there is rarely a second.
    private var dialogs: [PageDialogRequest] = [] {
        didSet { if dialogs.isEmpty, !oldValue.isEmpty { dialogClosedAt = Date() } }
    }
    /// A page runs again from when its dialog is closed, so the wait for its answer counts from then.
    private var dialogClosedAt = Date.distantPast
    private var dialogView: PageDialog?
    /// The dialog the page waits on, for `pane_read`.
    var openDialog: PageDialogRequest? { dialogs.first }

    override init(frame: NSRect) {
        super.init(frame: frame)
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 13)
        note.alignment = .center
        note.isHidden = true
        addSubview(note)
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor(white: 0.1, alpha: 1).cgColor
        cardLabel.textColor = NSColor(white: 0.6, alpha: 1)
        cardLabel.font = .systemFont(ofSize: 13)
        cardLabel.alignment = .center
        card.addSubview(cardLabel)
        card.isHidden = true
        addSubview(card)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// A window the engine made for a page of `kit`'s, put in this view at once: its own window would show, outside the panel, until a pane existed
    /// for it. It is loading already, so nothing is loaded here. Nil, with the window closed, when it can't be put in a view.
    convenience init?(adopting view: Zebkit.View, kit: Zebkit, address: String) {
        self.init(frame: NSRect(x: 0, y: 0, width: 760, height: 520))
        var error: UnsafeMutablePointer<CChar>?
        guard kit.attachNative(view, UInt(bitPattern: Unmanaged.passUnretained(self).toOpaque()), 0, 0, 760, 520, &error) else {
            NSLog("Varnick: Chromium couldn't put a window a page opened in a view: " + kit.take(error, or: "no reason given"))
            kit.close(view)
            return nil
        }
        self.kit = kit
        holdView(view)
        wanted = address
        connect(view, kit)
    }

    override var isFlipped: Bool { true }

    /// The page's CDP target, for `pane_read`; nil before the page is made.
    var targetID: String? {
        guard let kit, let view, let id = kit.targetID(view) else { return nil }
        defer { kit.free(id) }
        return String(cString: id)
    }

    fileprivate func owns(_ other: Zebkit.View?) -> Bool { other != nil && other == view }

    /// The page exists and hasn't closed: a retry that finds it gone (the site closed it) stops rather than making it again.
    var isOpen: Bool { view != nil && !closed }

    func showCard(_ message: String) {
        cardLabel.stringValue = message
        dismissResend()
        card.isHidden = false
        layoutCard()
        addSubview(card, positioned: .above, relativeTo: nil)
        // The pane was focused before there was a card, so the engine's view has the keys: the pane takes them, or typing would reach the error page under it.
        if let responder = window?.firstResponder as? NSView, responder.isDescendant(of: self) { window?.makeFirstResponder(self) }
    }

    func hideCard() {
        card.isHidden = true
        // The keyboard was kept from the page while the card was up (`acceptsFirstResponder`): the pane has it still, so the page gets it back.
        // Asked again when it runs: a click in between has focused the page already, and a second focus after its mouse-down blurs it (where-it-breaks, Focus and keys).
        if window?.firstResponder === self { ChromiumPump.shared.afterPump { [weak self] in if let self, self.window?.firstResponder === self { self.focusPage() } } }
    }

    /// While the card is up the pane takes focus itself, so keys don't reach the page under it.
    override var acceptsFirstResponder: Bool { !card.isHidden }

    private func layoutCard() {
        card.frame = bounds
        cardLabel.frame = bounds.insetBy(dx: 20, dy: max(0, bounds.height / 2 - 30))
    }

    func load(_ url: String) {
        dismissResend()
        approved = false
        wanted = url
        // A `#` of the document showing is a jump inside it, which commits nothing: there is no new page to wait for.
        asked = LoadFailure.isSame(url, as: committed) ? nil : url
        guard let kit, let view else { return makePage() }
        send { kit.loadURL(view, url) }
    }

    /// Sends the page somewhere at once. A page is asked whether it answers only when what was sent doesn't arrive (`askUnarrived`), since the
    /// engine's automation, once called on a view, can leave its page believing it has the keyboard (where-it-breaks). A load or a Reload has not
    /// arrived when 3 s after the server answered it (or refused) the page hasn't taken it; one the engine hasn't begun in 3 s (a jump inside the
    /// document, with no server to answer), when the engine is still at it. So a slow server is left to itself, and so is one waiting on a
    /// sign-in. While a question is out, what is sent takes its place.
    private func send(_ act: @escaping @MainActor () -> Void) {
        guard question == nil else { return onceAnswering(act) }
        Self.lastWait += 1
        let number = Self.lastWait
        arriving = processGone ? nil : Arriving(number: number, address: asked, again: act)
        let sent = wanted
        act()
        lookAtSent(number, sent)
        // An answer the page never took (a form's result, which isn't sent twice): what is sent after it waits behind it.
        if let untaken { lookAtUntaken(untaken) }
    }

    /// The look at a load the engine may not have begun. A jump the address already shows has landed, however long the document goes on loading.
    private func lookAtSent(_ number: Int, _ sent: String?) {
        look { page in
            guard let load = page.arriving, load.number == number, !load.begun, !page.shows(sent) else { return }
            page.askUnarrived { $0.lookAtSent(number, sent) }
        }
    }

    private func shows(_ address: String?) -> Bool {
        guard let kit, let view, let raw = kit.getURL(view) else { return false }
        defer { kit.free(raw) }
        return String(cString: raw) == address
    }

    /// Looks again `answerWait` from now, outside a pump.
    private func look(_ then: @escaping @MainActor (ChromiumPage) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerWait) { [weak self] in
            ChromiumPump.shared.afterPump { if let self { then(self) } }
        }
    }

    /// A navigation stage of the page's main frame, for what was sent it.
    private func noteArrival(_ json: String) {
        guard let stage = Self.object(json), stage["mainFrame"] as? Bool == true, let phase = stage["phase"] as? String else { return }
        switch phase {
        // "commit" says only that the engine is about to hand the page what it has: a stuck page's jump inside its document is told of it too.
        case "start":
            arriving?.begun = true
            // Only a Reload of a form's result is a POST of Varnick's: a form the page sends is its own (`rendererInitiated`).
            if stage["method"] as? String == "POST", stage["rendererInitiated"] as? Bool != true { arriving?.posts = true }
        // The server's answer, or its refusal: the page has only to take it. An aborted one (a download, a load another replaced) is not.
        case "response", "failure":
            guard arriving != nil, stage["netError"] as? Int != LoadFailure.abortedCode, untaken == nil else { return }
            Self.lastWait += 1
            untaken = Self.lastWait
            lookAtUntaken(Self.lastWait)
        default: return
        }
    }

    /// The wait runs from the first answer the page hasn't taken: one sent after it waits behind it, and the server's answer to that one may never
    /// be told.
    private func lookAtUntaken(_ number: Int) {
        look { page in
            // A form's result isn't asked about, and the answer stays untaken until the page takes it or the load ends.
            guard page.untaken == number, page.arriving?.posts != true else { return }
            page.untaken = nil
            page.askUnarrived { page in
                page.untaken = number
                page.lookAtUntaken(number)
            }
        }
    }

    private func arrived() {
        arriving = nil
        untaken = nil
    }

    /// Asks a page what was sent it hasn't arrived at, and sends it again when it answers. A page on a dialog, its own or a window's it shares a
    /// process with, runs nothing: `later` looks again.
    private func askUnarrived(later: (ChromiumPage) -> Void) {
        // Sending a form's result again would send the form again: it is left to the page, however long it takes.
        guard let load = arriving, !load.posts, question == nil, !closed, !processGone, let kit, let view else { return }
        if waitsOnDialog || family.contains(where: { -$0.dialogClosedAt.timeIntervalSinceNow < Self.answerWait }) { return later(self) }
        arriving = nil
        // No longer loading: it arrived with no load event to say so (a jump), became a download, or there was nothing to show.
        guard kit.isLoading(view) else { return }
        NSLog("Varnick: a page hasn't taken what was sent it: asking whether it answers")
        onceAnswering(load.again)
        asked = load.address
    }

    /// However a load ends (committed, failed, made a download, cancelled), the engine is then idle, and there is no address on the way. One waiting
    /// on the question hasn't been sent, so it stays. Not inside a pump.
    private func forgetEndedLoad() {
        guard question == nil, let kit, let view, !kit.isLoading(view) else { return }
        asked = nil
        untaken = nil
    }

    /// The address asked for is not on its way any more though the engine may never be idle: it became a download, or the page took itself elsewhere.
    private func forgetAsked() {
        guard question == nil else { return }
        asked = nil
        arriving = nil
    }

    /// A link or a script of the page's began a navigation of its main frame, which replaces one asked for that had not committed.
    private func forgetAskedIfThePageLeft(_ json: String) {
        guard let stage = Self.object(json), stage["phase"] as? String == "start", stage["mainFrame"] as? Bool == true,
              stage["rendererInitiated"] as? Bool == true else { return }
        forgetAsked()
    }

    func reload() {
        guard let kit, let view else { return makePage() }
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, self.view == view else { return }
            self.forgetEndedLoad()
            // Asked before anything is sent, so the question shows at once over a page that is stuck too.
            if self.asked == nil, self.document?.sentForm == true { return self.askResend() }
            self.send { [weak self] in
                // Another page on its way (or stopped for the question) is asked for by its address, since a reload would give the one being left.
                // A page that was only still loading is reloaded; its address may have a `#`, which loading it again would only jump to.
                if let url = self?.asked { kit.loadURL(view, url) } else { kit.reload(view) }
            }
        }
    }

    // MARK: A form is not sent again without the user's word

    /// What a navigation of the main frame brings: its address, and whether a form went with it, which a reload would send again.
    private struct Document {
        var address: String
        var sentForm: Bool
    }
    /// The one showing, the ones on their way by the engine's id, and the last of those to be answered, which the next commit shows.
    private var document: Document?
    private var navigations: [String: Document] = [:]
    private var answeredNavigation: Document?
    /// The user picked "Send again", and the reload has not begun. And Back or Forward was picked: it sends nothing (the engine has a form's
    /// result from its cache or not at all), though it may look like a reload.
    private var approved = false
    private var travelling = false
    private var resendQuestion: PageDialog?

    /// Keeps track of what each navigation brings, and says of one that is beginning whether to refuse it: it would send the form of the
    /// document showing again, which only a reload does, whoever asked for it (the menu, a CDP client). Inside the engine's callback.
    private func refusesResend(_ json: String) -> Bool {
        guard let stage = Self.object(json), stage["mainFrame"] as? Bool == true, let phase = stage["phase"] as? String,
              let id = stage["navigationId"] as? String else { return false }
        let address = (stage["redirectChain"] as? [String])?.last ?? stage["url"] as? String ?? ""
        let posted = stage["method"] as? String == "POST"
        switch phase {
        case "start":
            let allowed = approved || travelling
            approved = false
            travelling = false
            // A form the page sends, its own reload and its own Back are the page's (`rendererInitiated`): left to the engine.
            if !allowed, posted, stage["rendererInitiated"] as? Bool != true,
               document.map({ $0.sentForm && LoadFailure.isSame(address, as: $0.address) }) ?? true { return true }
            navigations[id] = Document(address: address, sentForm: posted)
        case "redirect":
            navigations[id]?.address = address
            // A 307 and a 308 send the form on. After any other the browser asks with a GET, which the stages go on calling a POST.
            if let status = stage["responseStatus"] as? Int, status != 307, status != 308 { navigations[id]?.sentForm = false }
        case "response", "failure":
            guard stage["netError"] as? Int != LoadFailure.abortedCode else { return false }
            var arriving = navigations[id] ?? Document(address: address, sentForm: posted)
            arriving.address = address
            navigations[id] = arriving
            answeredNavigation = arriving
        // Back to a page the engine kept whole: it shows with no commit to say so.
        case "activation":
            document = Document(address: address, sentForm: posted)
            travelling = false
        default: break
        }
        return false
    }

    /// A new document shows: the question about the last one goes. Inside the engine's callback, so what the next navigation is held against is
    /// there before it asks.
    private func documentCommitted() {
        guard let answeredNavigation else { return }
        document = answeredNavigation
        self.answeredNavigation = nil
        navigations = [:]
        travelling = false
        ChromiumPump.shared.afterPump { [weak self] in self?.dismissResend() }
    }

    /// Drawn by Varnick over the page, once: asked again while it is up, it stays and nothing is sent.
    private func askResend() {
        guard resendQuestion == nil, !closed, view != nil, card.isHidden else { return }
        let hadKeys = pageHoldsKeys || window?.firstResponder === self
        let question = PageDialog.resend { [weak self] choice in self?.answerResend(choice) }
        question.frame = bounds
        addSubview(question, positioned: .above, relativeTo: nil)
        resendQuestion = question
        if hadKeys { question.takeKeys() }
    }

    private func dismissResend() {
        guard let question = resendQuestion else { return }
        let held = question.holdsKeys
        question.removeFromSuperview()
        resendQuestion = nil
        guard held, !closed else { return }
        window?.makeFirstResponder(self)
        if window?.isKeyWindow == true { focusPage() }
    }

    private func answerResend(_ choice: ResendChoice) {
        dismissResend()
        guard let kit, let view else { return }
        switch choice {
        case .cancel: break
        case .send:
            ChromiumPump.shared.afterPump { [weak self] in
                guard let self, self.view == view else { return }
                self.send { [weak self] in
                    self?.approved = true
                    kit.reload(view)
                    ChromiumPump.shared.wake(afterMilliseconds: 0)
                }
            }
        case .openWithout:
            // Without the `#`, which alone would only jump inside the page showing.
            guard var address = URLComponents(string: self.address) else { return }
            address.fragment = nil
            guard let url = address.string else { return }
            ChromiumPump.shared.afterPump { [weak self] in
                guard let self, self.view == view else { return }
                self.load(url)
                ChromiumPump.shared.wake(afterMilliseconds: 0)
            }
        }
    }

    // MARK: A page that has stopped answering

    /// How long what is sent a page is given to arrive before the page is asked, and how long it is then given to run one line of script before it
    /// counts as stuck in its own.
    private static let answerWait: TimeInterval = 3
    /// The load or reload last sent that hasn't arrived: the address it is for, what sends it again, and whether the engine has said it began.
    private struct Arriving {
        let number: Int
        let address: String?
        let again: @MainActor () -> Void
        var begun = false
        var posts = false
    }
    private var arriving: Arriving?
    /// Set from the server's answer until the page takes it: the number of that wait.
    private var untaken: Int?
    private static var lastWait = 0
    /// The questions put to pages that the engine hasn't answered, by number: the number is what goes through the engine, so an answer that comes
    /// late, or for a page that is gone, finds nothing.
    private static var answers: [Int: @MainActor () -> Void] = [:]
    /// What takes a question's subscription reply, by its number: the engine's error, nil when the page's dialogs are the user's.
    private static var subscriptions: [Int: @MainActor (String?) -> Void] = [:]
    private static var lastQuestion = 0
    /// The number of this page's question, while one is out, and what to do when it is answered: the last thing asked of the page.
    private var question: Int?
    /// The last thing asked of the page, waiting for its answer: one asked later takes its place.
    private var onceAnswered: (@MainActor () -> Void)?
    /// The page that opened this window, and the windows this one opened: they may run in one process, where a dialog of one stops them all.
    private weak var opener: ChromiumPage?
    private let windows = NSHashTable<ChromiumPage>.weakObjects()
    private var family: [ChromiumPage] { [self] + [opener].compactMap { $0 } + windows.allObjects }
    private var waitsOnDialog: Bool { family.contains { !$0.dialogs.isEmpty } }
    /// A page whose process has died. The engine says nothing of it, but the page's view loses the one that drew it. A class under another name
    /// in a new engine only means the question is put to such a page too, and it is opened again after the wait.
    private var processGone: Bool { subviews.contains { String(describing: type(of: $0)) == "WebContentsViewCocoa" && $0.subviews.isEmpty } }

    /// Does `act` once the page has said its title. A page stuck in its own script says none, and takes no reload and no address either,
    /// its renderer never getting to them: one that hasn't answered in `answerWait` is closed, which ends that process, and opened again at
    /// `wanted`. What it held (what was typed, its history, its CDP target) goes with it. A load still on its way holds the answer back, so it is
    /// stopped first and `act` sends it again. A page waiting on a dialog, its own or one of a window it opened or was opened by, runs nothing
    /// and is not stuck.
    private func onceAnswering(_ act: @escaping @MainActor () -> Void) {
        // A dead page takes the load or reload at once, and so does one on a dialog. What was waiting is dropped, with its question.
        guard !waitsOnDialog, !processGone else {
            question = nil
            onceAnswered = nil
            return act()
        }
        onceAnswered = act
        guard question == nil else { return }
        Self.lastQuestion += 1
        let number = Self.lastQuestion
        question = number
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, self.question == number, let kit = self.kit, let view = self.view else { return }
            if kit.isLoading(view) { kit.stop(view) }
            Self.answers[number] = { [weak self] in self?.answered(number) }
            // A view the engine's automation has been called on closes its dialogs by itself (Playwright's rule for a page nobody listens to), unless subscribed.
            Self.subscriptions[number] = { [weak self] failure in self?.subscribed(number, failure) }
            kit.automationCall(view, "Page.updateSubscription", #"{"event":"dialog","enabled":true}"#, { _, _, error, data in
                let number = Int(bitPattern: data)
                let failure = error.map { String(cString: $0) }
                MainActor.assumeIsolated { ChromiumPage.subscriptions.removeValue(forKey: number)?(failure) }
            }, UnsafeMutableRawPointer(bitPattern: number))
            ChromiumPump.shared.wake(afterMilliseconds: 0)
            self.waitFor(number)
        }
    }

    /// The title is asked for only once the page's dialogs are the user's: asked without, they would close by themselves. When that fails, what was
    /// asked runs with no question, and a page that is stuck takes neither a load nor a reload.
    private func subscribed(_ number: Int, _ failure: String?) {
        if let failure {
            NSLog("Varnick: a page wasn't asked whether it answers, since its dialogs could close by themselves: \(failure)")
            Self.answers.removeValue(forKey: number)?()
            return
        }
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, self.question == number, let kit = self.kit, let view = self.view else { return Self.answers[number] = nil }
            // `Frame.title`, which the page's own process answers and no click comes with: `evaluate`, and Playwright's `Frame.evaluateExpression`, count as one.
            kit.automationCall(view, "Frame.title", "{}", { _, _, _, data in
                let number = Int(bitPattern: data)
                MainActor.assumeIsolated { ChromiumPage.answers.removeValue(forKey: number)?() }
            }, UnsafeMutableRawPointer(bitPattern: number))
            ChromiumPump.shared.wake(afterMilliseconds: 0)
        }
    }

    private func waitFor(_ number: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.answerWait) { [weak self] in
            ChromiumPump.shared.afterPump { self?.unanswered(number) }
        }
    }

    /// Inside a pump, so what was asked waits for it to return. The question stays until then, so what is asked in between still takes its place.
    private func answered(_ number: Int) {
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, self.question == number, let act = self.onceAnswered else { return }
            // A dialog that came up while the question was out: the title is answered from inside it, and what was asked would close it unseen.
            if self.waitsOnDialog { return DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.answered(number) } }
            self.question = nil
            self.onceAnswered = nil
            if self.isOpen { act() }
        }
    }

    private func unanswered(_ number: Int) {
        Self.subscriptions[number] = nil
        guard question == number, !closed else { return Self.answers[number] = nil }
        // Gone from `answers`: the page has answered, and what was asked is about to run.
        guard Self.answers[number] != nil else { return }
        // A dialog that came up while the question was out may hold its answer until the user has answered the dialog: wait on.
        if waitsOnDialog || family.contains(where: { -$0.dialogClosedAt.timeIntervalSinceNow < Self.answerWait }) { return waitFor(number) }
        Self.answers[number] = nil
        NSLog("Varnick: a page didn't answer in \(Int(Self.answerWait)) s: closed and opened again")
        let hadKeys = pageHoldsKeys
        // The address on the way, else the document that is stuck, at the # last asked for: not an address that became a download.
        let sameDocument = wanted.map { LoadFailure.isSame($0, as: committed) } ?? false
        wanted = asked ?? (committed.isEmpty || sameDocument ? wanted : committed)
        discardPage(because: "its page stopped answering")
        makePageNow()
        if hadKeys { focusPage() }
    }

    /// How far the page is zoomed, in percent (`PageZoom`): the pane's, kept in its record (`ClaudeSession.zoomPage`).
    private(set) var zoom = PageZoom.standard
    private var zoomQueued = false

    /// zebkit has no zoom call, so the level is CSS `zoom` on the document's root element, set by script (ADR 0048's amendment of 2026-12-15). It belongs to the document, so each
    /// load puts it back (`connect`).
    func setZoom(_ percent: Int) {
        guard percent != zoom else { return }
        zoom = percent
        applyZoom()
    }

    /// Sets the level on the document showing now. Queued after the pump under way like every engine call that doesn't wait on one, and once for any number of changes before it runs.
    private func applyZoom() {
        guard !zoomQueued else { return }
        zoomQueued = true
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self else { return }
            self.zoomQueued = false
            guard !self.closed, let kit = self.kit, let view = self.view else { return }
            PageZoom.script(percent: self.zoom).withCString { kit.evaluate(view, $0, nil, nil) }
            ChromiumPump.shared.wake(afterMilliseconds: 0)
        }
    }

    /// A new document of the page's own (an http or https one, not the engine's error page) starts at 100 whatever the last one was: its level is set again. At 100 there is nothing to set.
    private func zoomNewDocument() {
        if zoom != PageZoom.standard { applyZoom() }
    }

    /// Gives a ⌘ key to the main menu (Edit's six) when a page holds the keyboard, and says whether the menu took it: the engine's view
    /// passes no key it leaves on to the menu, so the menu goes first and the page's keydown never sees those keys (where-it-breaks, Focus and keys).
    static func giveMenuKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), let responder = event.window?.firstResponder as? NSView else { return false }
        var view: NSView? = responder
        while let above = view, !(above is ChromiumPage) { view = above.superview }
        // The pane itself has the keyboard while its card is up: nothing goes to the page under it.
        guard let page = view as? ChromiumPage, responder !== page else { return false }
        if event.type == .keyDown, let key = event.charactersIgnoringModifiers?.lowercased(), !event.modifierFlags.contains(.control),
           !event.modifierFlags.contains(.option) {
            let shift = event.modifierFlags.contains(.shift)
            let name: String? = key == "a" && !shift ? "selectAll" : key == "z" ? (shift ? "redo" : "undo") : nil
            if let name, page.onEditKey(name) { return true }
        }
        return NSApp.mainMenu?.performKeyEquivalent(with: event) ?? false
    }

    /// The engine's view, or something inside it, is the window's first responder: the page has the keyboard and a refocus would only blur it.
    /// False while the card is up (the pane itself holds the keys then).
    var pageHoldsKeys: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder !== self && responder.isDescendant(of: self)
    }

    func focusPage() {
        if let shown = resendQuestion ?? dialogView { return shown.takeKeys() }
        guard let kit, let view, card.isHidden else { window?.makeFirstResponder(self); return }
        kit.focus(view)
    }

    /// The pane closed: the page goes with it (on macOS a page outlives its superview until it is closed). Its downloads are cancelled.
    func close() {
        closed = true
        discardPage(because: "its pane closed")
    }

    /// Closes the engine's page, leaving this view to hold another: its downloads are cancelled (`reason` says why), its callbacks cleared and
    /// its dialogs refused.
    private func discardPage(because reason: String) {
        question = nil
        onceAnswered = nil
        arrived()
        dismissResend()
        document = nil
        navigations = [:]
        answeredNavigation = nil
        approved = false
        travelling = false
        dropUploads()
        guard let kit, let view else { return }
        holdView(nil)
        parked = nil
        for (id, file) in saving {
            _ = id.withCString { kit.cancelDownload(view, $0) }
            // Its own pane is going; an opener's pane that shows it too is told.
            onDownload(PageDownload(id: id, stage: .ended, line: "Didn't save \(file.lastPathComponent): \(reason)."))
        }
        saving.values.forEach(Self.discard)
        saving = [:]
        progressTold = [:]
        kit.onLoad(view, nil, nil)
        kit.onTitle(view, nil, nil)
        kit.onClose(view, nil, nil)
        kit.onDialog(view, nil, nil)
        kit.onDialogClosed(view, nil, nil)
        for dialog in dialogs { _ = kit.dialogRespond(view, dialog.id, false, nil) }
        dialogs = []
        showDialog()
        kit.onWindowOpen(view, nil, nil)
        kit.onDownload(view, nil, nil)
        kit.onDownloadProgress(view, nil, nil)
        kit.onContextMenu(view, nil, nil)
        kit.onNavigation(view, nil, nil)
        kit.close(view)
    }

    /// The page, or what Varnick shows over it (a card, a dialog), has just been given the keyboard, by a click or by any `focus()`.
    var onKeys: () -> Void = {}
    private var keysWatch: NSKeyValueObservation?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if isShared { settleHolder() }
        // The window is what hears of every way the keyboard can come here: a click is the engine view's own, which Varnick doesn't see taken.
        keysWatch = window?.observe(\.firstResponder) { [weak self] window, _ in
            MainActor.assumeIsolated {
                guard let self, let holder = window.firstResponder as? NSView, holder.isDescendant(of: self) else { return }
                self.onKeys()
            }
        }
        makePage()
        // A page shown again (its tab was left and is back) is told its bounds once more, which makes it draw (unverified: the engine's view outlives its superview).
        if window != nil, parked == nil, let kit, let view, bounds.width >= 1, bounds.height >= 1 { kit.setBounds(view, 0, 0, Int32(bounds.width), Int32(bounds.height)) }
    }

    /// Made on the next turn of the main queue, never inside the layout pass or the view move that asked: the engine's first pump may call back
    /// into the session's published state.
    private func makePage() {
        guard view == nil, !pageQueued else { return }
        pageQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pageQueued = false
            self.makePageNow()
        }
    }

    private func show(_ problem: String) {
        note.stringValue = problem
        note.isHidden = false
    }

    /// Panes whose note says the engine can't be had, so a start that settles (from another pane's Reload) makes their pages too.
    private static let showingUnavailable = NSHashTable<ChromiumPage>.weakObjects()

    fileprivate static func askAgainWhereNoteShown() {
        for page in showingUnavailable.allObjects {
            showingUnavailable.remove(page)
            page.note.isHidden = true
            page.makePage()
        }
    }

    /// Added to the note when the engine can't be had, for a pane that has something else to offer (an app's address).
    var unavailableHint: String?

    override func setFrameSize(_ newSize: NSSize) {
        if newSize != frame.size { resizes += 1 }
        super.setFrameSize(newSize)
        note.frame = bounds.insetBy(dx: 20, dy: max(0, bounds.height / 2 - 60))
        layoutCard()
        dialogView?.frame = bounds
        resendQuestion?.frame = bounds
        guard let kit, let view, newSize.width >= 1, newSize.height >= 1 else { return makePage() }
        // A parked view is in another window, whose size it keeps until it comes back.
        if parked == nil { kit.setBounds(view, 0, 0, Int32(newSize.width), Int32(newSize.height)) }
    }

    private func makePageNow() {
        guard view == nil, !closed, isShared || (window != nil && bounds.width >= 1 && bounds.height >= 1), let url = wanted, !url.isEmpty else { return }
        // The engine is asked for once while it starts: every layout pass lands here.
        guard !waitingForEngine else { return }
        switch ChromiumEngine.engine(whenSettled: { [weak self] in
            guard let self else { return }
            self.waitingForEngine = false
            // The start's note goes; a pane that can't make its page now (it left the window) shows nothing, and one that can shows its page or why not.
            self.note.isHidden = true
            self.makePage()
        }) {
        case .starting:
            waitingForEngine = true
            show("Starting Chromium. This page opens when it is up.")
        case .unavailable(let reason):
            show(reason + (unavailableHint.map { " " + $0 } ?? ""))
            Self.showingUnavailable.add(self)
        case .running(let kit):
            // The window gets the keyboard back if the making takes it (`TabWindow.stayingOpen` has why).
            let make = { self.attachedView(kit, url) }
            // The overlay (a card, Settings, the launcher) with the keyboard over this window gets it back the same way (`SearchOverlayWindow.stayingOpen`).
            let held: () -> Zebkit.View? = { (self.window as? TabWindow).map({ $0.stayingOpen(make) }) ?? make() }
            guard let view = SearchOverlayWindow.stayingOpen(held) else { return }
            note.isHidden = true
            self.kit = kit
            committed = ""
            asked = url
            onNewPage()
            holdView(view)
            connect(view, kit)
            ChromiumPump.shared.wake(afterMilliseconds: 0)
        }
    }

    /// A new page at `url`, in this view at its size or in its parking window (`wantsParking`), or nil with the reason shown.
    private func attachedView(_ kit: Zebkit, _ url: String) -> Zebkit.View? {
        let parking = wantsParking || bounds.width < 1 || bounds.height < 1 ? makeParking() : nil
        let holder: NSView = parking?.contentView ?? self
        let width = Int32(holder.bounds.width), height = Int32(holder.bounds.height)
        guard let view = kit.viewNew(url, width, height) else {
            show("Chromium couldn't open a page.")
            return nil
        }
        var error: UnsafeMutablePointer<CChar>?
        guard kit.attachNative(view, UInt(bitPattern: Unmanaged.passUnretained(holder).toOpaque()), 0, 0, width, height, &error) else {
            show("Chromium couldn't be put in the pane: " + kit.take(error, or: "no reason given"))
            kit.close(view)
            return nil
        }
        parked = parking
        return view
    }

    /// Every callback of this page, unretained (`close()` clears them). Each runs inside a pump: a loop waits for `afterPump`, work on the pane is
    /// queued (`later`), and what the engine waits on or a freed view needs is done at once (`now`).
    private func connect(_ view: Zebkit.View, _ kit: Zebkit) {
        let me = Unmanaged.passUnretained(self).toOpaque()
        // Fullscreen is denied, since what the engine's would do inside the panel is untried (ADR 0048).
        _ = kit.setFullscreenPolicy(view, Zebkit.fullscreenDeny)
        // Every stage of a navigation is answered "continue" inside its callback (an unanswered one holds the page until the engine's 30 s deadline); the pane
        // reads the main frame's stages for its card (`LoadFailure`).
        kit.onNavigation(view, { view, request, json, data in
            guard let data else { return }
            let text = json.map { String(cString: $0) } ?? ""
            // A popup is decided for by its opener's handler until it has its own, with the popup as the view: only the page's own view is its stages.
            nonisolated(unsafe) let from = view
            nonisolated(unsafe) var refused = false
            ChromiumPage.now(data) { page in
                refused = page.owns(from) && page.refusesResend(text)
                if let request { _ = page.kit?.navigationRespond(request, refused ? Zebkit.navigationCancel : Zebkit.navigationContinue, nil, nil) }
            }
            if refused { return ChromiumPage.later(data) { $0.askResend() } }
            guard json != nil else { return }
            ChromiumPage.later(data) { page in
                guard page.owns(from) else { return }
                page.noteArrival(text)
                page.forgetAskedIfThePageLeft(text)
                page.onNavigation(text)
            }
        }, me)
        // Committed moves the address; committed and finished both say a page loaded, failed that a load did not (a failed load of the engine's own error
        // page is told by what its address is: only an http or https one is a page of the site, as with `checkAddress`).
        kit.onLoad(view, { _, event, url, data in
            guard let url, let data else { return }
            let text = String(cString: url)
            let isPage = text.hasPrefix("http://") || text.hasPrefix("https://")
            // What was sent has arrived, also when it is the engine's error page, which only tells that it finished.
            if event == Zebkit.loadCommitted || event == Zebkit.loadFinished && text.hasPrefix("chrome-error:") {
                ChromiumPage.now(data) { $0.documentCommitted() }
                ChromiumPage.later(data) {
                    $0.arrived()
                    $0.dropUploads()
                }
            }
            switch event {
            case Zebkit.loadCommitted:
                ChromiumPage.later(data) { page in
                    guard isPage else { return }
                    // A reload after the page closed itself opens where it was, not where it started.
                    page.wanted = text
                    page.committed = text
                    page.asked = nil
                    page.seenAddress = text
                    page.titleSource = page.titleSource == .errorPage ? .awaited : .page
                    page.onURL(text)
                    page.onLoaded()
                    page.zoomNewDocument()
                }
            case Zebkit.loadFinished:
                guard isPage else { return }
                ChromiumPage.later(data) { page in
                    // No title came for the page that followed the error page: "Error" goes, and the pane is named as one with no title is.
                    if page.titleSource == .awaited {
                        page.titleSource = .page
                        page.title = ""
                        page.onTitle("")
                    }
                    page.onLoaded()
                    // The backstop for a commit that came before the document had a root element.
                    page.zoomNewDocument()
                }
            case Zebkit.loadFailed:
                ChromiumPage.later(data) {
                    if $0.titleSource == .page { $0.titleSource = .failed }
                    $0.onLoadFailed(text)
                }
            default:
                return
            }
        }, me)
        kit.onTitle(view, { _, title, data in
            guard let title, let data else { return }
            let text = String(cString: title)
            ChromiumPage.later(data) {
                switch $0.titleSource {
                case .failed: $0.titleSource = .errorPage
                case .awaited: $0.titleSource = .page
                case .page, .errorPage: break
                }
                $0.title = text
                $0.onTitle(text)
            }
        }, me)
        // The page closed itself (window.close()): the engine has freed the view, so it goes at once, and the downloads it started run on unreported.
        kit.onClose(view, { _, data in
            guard let data else { return }
            ChromiumPage.now(data) { page in
                page.holdView(nil)
                page.parked = nil
                ChromiumPage.watchForWrites(page.saving, origin: page.wanted, told: page.onDownload)
                page.saving = [:]
                page.progressTold = [:]
                page.dialogs = []
            }
            ChromiumPage.later(data) { page in
                page.dropUploads()
                page.dismissResend()
                page.showDialog()
                if let leave = page.onClosedItself { leave() } else { page.show("The page closed itself. Reload to open it again.") }
            }
        }, me)
        // alert, confirm and prompt are held, which leaves the pump running, and asked in the pane (`PageDialog`); "leave this page?" leaves at once.
        kit.onDialog(view, { view, dialog, data in
            guard let view, let dialog, let data else { return }
            // At 41 of zebkit_dialog, whether the engine holds the page for an answer.
            guard dialog.load(fromByteOffset: 41, as: Bool.self) else { return }
            let id = dialog.load(as: UInt64.self)
            let leaves = dialog.load(fromByteOffset: 8, as: Int32.self) == Zebkit.beforeUnloadDialog
            let request = PageDialogRequest(dialog)
            nonisolated(unsafe) let from = view
            ChromiumPage.now(data) { page in
                // A popup is decided for by its opener's handler until it has its own: that one is cancelled, having no pane to be asked in yet.
                guard let request, page.owns(from) else {
                    _ = page.kit?.dialogRespond(from, id, leaves, nil)
                    return
                }
                page.dialogs.append(request)
                ChromiumPump.shared.afterPump { [weak page] in page?.showDialog() }
            }
        }, me)
        // Answered here, by a session over CDP, or gone with its page: it leaves the pane.
        kit.onDialogClosed(view, { _, id, _, _, data in
            guard let data else { return }
            ChromiumPage.now(data) { page in
                page.dialogs.removeAll { $0.id == id }
                ChromiumPump.shared.afterPump { [weak page] in page?.showDialog() }
            }
        }, me)
        kit.onWindowOpen(view, { _, opened, url, data in
            guard let opened, let data else { return }
            let address = url.map { String(cString: $0) } ?? ""
            ChromiumPage.now(data) { $0.pageWindowOpened(opened, address: address) }
        }, me)
        kit.onDownload(view, { _, request, json, data in
            guard let request, let json, let data else { return }
            let asked = String(cString: json)
            ChromiumPage.now(data) { $0.answerDownload(request, asked) }
        }, me)
        kit.onDownloadProgress(view, { _, json, data in
            guard let json, let data else { return }
            let report = String(cString: json)
            ChromiumPage.now(data) { $0.downloadProgressed(report) }
        }, me)
        // With a function set the engine shows no menu of its own: the menu is shown after the pump (`showMenu`).
        kit.onContextMenu(view, { _, json, data in
            guard let json, let data, let menu = ChromiumPage.object(String(cString: json)), let id = (menu["menuId"] as? NSNumber)?.uint64Value else { return }
            let items = menu["items"] as? [[String: Any]] ?? []
            nonisolated(unsafe) let taken = items
            let point = NSPoint(x: (menu["x"] as? NSNumber)?.doubleValue ?? 0, y: (menu["y"] as? NSNumber)?.doubleValue ?? 0)
            ChromiumPage.now(data) { page in
                page.menuItems = taken
                ChromiumPump.shared.afterPump { [weak page] in page?.showMenu(id, at: point) }
            }
        }, me)
    }

    /// Draws the oldest waiting dialog over the page, or takes down one that is answered. It takes the keyboard only from its own page, never from
    /// another pane, and gives it back.
    private func showDialog() {
        if let shown = dialogView, shown.request?.id != dialogs.first?.id {
            let held = shown.holdsKeys
            shown.removeFromSuperview()
            dialogView = nil
            if held, !closed {
                window?.makeFirstResponder(self)
                // The engine's focus brings its window forward: never from a window the user is not in.
                if dialogs.isEmpty, window?.isKeyWindow == true { focusPage() }
            }
        }
        guard !closed, dialogView == nil, let request = dialogs.first else { return }
        let hadKeys = resendQuestion == nil && (pageHoldsKeys || window?.firstResponder === self)
        let dialog = PageDialog(request) { [weak self] accept, text in self?.answerDialog(request.id, accept, text) }
        dialog.frame = bounds
        // Varnick's own question stays on top.
        addSubview(dialog, positioned: resendQuestion == nil ? .above : .below, relativeTo: resendQuestion)
        dialogView = dialog
        if hadKeys { dialog.takeKeys() }
    }

    func answerDialog(_ id: UInt64, _ accept: Bool, _ text: String) {
        guard let kit, let view else { return }
        _ = text.withCString { kit.dialogRespond(view, id, accept, $0) }
        dialogs.removeAll { $0.id == id }
        showDialog()
        ChromiumPump.shared.wake(afterMilliseconds: 0)
    }

    /// The engine's menu for what was right-clicked, with its own items (Inspect Element isn't among them), as the system's menu, which runs its
    /// tracking loop until the menu closes: so never inside a pump, whose wait would hold the engine until then. Varnick shows it itself, since
    /// zebkit's `context_menu_show` opens it from a task of the engine's, inside a pump. `point` is the click, from the page's top left.
    private func showMenu(_ id: UInt64, at point: NSPoint) {
        // A parked page is in a window nobody sees.
        guard !closed, !showingMenu, parked == nil, window != nil else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in menuItems {
            guard let command = entry["id"] as? String else {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(title: entry["title"] as? String ?? command, action: #selector(menuChose(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = command
            item.tag = Int(id)
            item.isEnabled = (entry["enabled"] as? NSNumber)?.boolValue ?? true
            menu.addItem(item)
        }
        showingMenu = true
        defer { showingMenu = false }
        menu.popUp(positioning: nil, at: point, in: self)
    }

    /// Every item is the engine's to run, except Reload, Back and Forward on a form's result: the engine's Reload does nothing there, saying
    /// nothing, so it is Varnick's, and Back and Forward too, to be known for what they are (`travelling`).
    @objc private func menuChose(_ item: NSMenuItem) {
        guard let command = item.representedObject as? String else { return }
        let menu = UInt64(item.tag)
        ChromiumPump.shared.afterPump { [weak self] in
            guard let self, !self.closed, let kit = self.kit, let view = self.view else { return }
            let sentForm = self.document?.sentForm == true
            switch command {
            case "reload" where sentForm: self.reload()
            case "back" where sentForm: self.travelling = true; kit.goBack(view)
            case "forward" where sentForm: self.travelling = true; kit.goForward(view)
            default:
                var error: UnsafeMutablePointer<CChar>?
                if !command.withCString({ kit.runContextMenu(view, menu, $0, &error) }) {
                    NSLog("Varnick: Chromium's menu command \(command) didn't run: " + kit.take(error, or: "no reason given"))
                }
            }
            ChromiumPump.shared.wake(afterMilliseconds: 0)
        }
    }

    /// A window this page opened becomes a page of its own on the next turn of the main queue, never inside this pump; until then `popup` holds it.
    private func pageWindowOpened(_ opened: Zebkit.View, address: String) {
        guard let kit, let popup = ChromiumPage(adopting: opened, kit: kit, address: address) else { return }
        popup.opener = self
        windows.add(popup)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { if self.closed { popup.close() } else { self.onPageWindow(popup) } }
        }
    }

    // MARK: Downloads

    /// The file is made off the main thread, since the first one in Downloads may wait on macOS's permission prompt, which a pump must not: the engine
    /// holds the download for its answer (30 s), given by `reserved`.
    private func answerDownload(_ request: OpaquePointer, _ json: String) {
        guard let asked = Self.object(json), let id = asked["downloadId"] as? String else { return }
        forgetAsked()
        let name = asked["suggestedName"] as? String ?? ""
        // The watcher on CDP hears of this download too, and adds no note over what this one says.
        DownloadWatch.hookSaw(url: asked["url"] as? String ?? "")
        let total = (asked["totalBytes"] as? NSNumber)?.int64Value
        let deadline = (asked["deadlineUnixMs"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        nonisolated(unsafe) let token = request
        DispatchQueue.global().async {
            let made = Result { try Self.reserveDownload(named: name) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.reserved(made, for: token, id: id, name: name, total: total, deadline: deadline) }
            }
        }
    }

    /// Saves the download at the file made for it, or cancels it with the reason said in the pane. The header doesn't say the request outlives
    /// the engine's deadline, so past it (less a margin) there is no answer, and a page that has gone took its downloads with it.
    private func reserved(_ made: Result<URL, Error>, for request: OpaquePointer, id: String, name: String, total: Int64?, deadline: Date?) {
        let what = name.isEmpty ? "the download" : name
        guard let kit, view != nil, !closed, deadline.map({ Date() < $0.addingTimeInterval(-2) }) ?? true else {
            if let file = try? made.get() { Self.discard(file) }
            // Closed by the user, nobody is left to tell; a page that closed itself, or a wait that ran out, is said where the page's notes go.
            if !closed {
                onDownload(PageDownload(id: id, stage: .ended, line: view == nil ? "Didn't save \(what): the page closed." : "Didn't save \(what): it timed out waiting for the Downloads folder."))
            }
            return
        }
        do {
            let file = try made.get()
            Self.reservedFiles.insert(file)
            var error: UnsafeMutablePointer<CChar>?
            guard kit.downloadRespond(request, Zebkit.downloadSave, file.path, &error) else {
                Self.discard(file)
                throw ChromiumFailure(kit.take(error, or: "the engine had given up on it"))
            }
            saving[id] = file
            let size = total.map { ", " + Self.bytes($0) } ?? ""
            onDownload(PageDownload(id: id, stage: .started, line: "Downloading \(file.lastPathComponent)\(size)", fraction: total.map { _ in 0 }, cancel: canceller(id)))
        } catch {
            _ = kit.downloadRespond(request, Zebkit.downloadCancel, nil, nil)
            onDownload(PageDownload(id: id, stage: .ended, line: "Couldn't save \(what): " + ((error as? ChromiumFailure)?.reason ?? error.localizedDescription)))
        }
    }

    /// A download the watcher on CDP tells of, which no hook answered: a session driving the page set the download behavior, which goes ahead of the hook
    /// (`DownloadWatch`). Its file is the client's, so it is neither marked as downloaded nor removed here.
    func showWatched(_ note: PageDownloadEvents.Note, cancel: @escaping () -> Void) {
        let stage: PageDownload.Stage = note.stage == .started ? .started : note.stage == .receiving ? .receiving : .ended
        // At its first note, whatever that says (a quick one is told of only once it has ended), and not later: an address may have been typed since.
        if watched.insert(note.guid).inserted { forgetAsked() }
        onDownload(PageDownload(id: "cdp-" + note.guid, stage: stage, line: note.line, fraction: note.fraction,
                                file: note.file.map { URL(fileURLWithPath: $0) }, cancel: note.stage == .ended ? nil : cancel))
    }

    /// What a note's Cancel does: the engine reports the download cancelled, which ends the note.
    private func canceller(_ id: String) -> () -> Void {
        { [weak self] in
            guard let self, !self.closed, let kit = self.kit, let view = self.view else { return }
            _ = id.withCString { kit.cancelDownload(view, $0) }
        }
    }

    /// An end is marked as downloaded at once, inside the pump, so a pane closed in the same turn can't lose it. Notes are queued.
    private func downloadProgressed(_ json: String) {
        guard let report = Self.object(json), let id = report["downloadId"] as? String, let file = saving[id] else { return }
        guard report["done"] as? Bool == true else {
            guard report["state"] as? String == "in-progress" else { return }
            let now = Date()
            if let told = progressTold[id], now.timeIntervalSince(told) < 0.5 { return }
            progressTold[id] = now
            let received = (report["receivedBytes"] as? NSNumber)?.int64Value ?? 0
            // The engine's total is 0 when the server didn't give one.
            let total = (report["totalBytes"] as? NSNumber)?.int64Value ?? 0
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard self.saving[id] != nil else { return }
                    let fraction = total > 0 ? min(1, Double(received) / Double(total)) : nil
                    let so = fraction.map { "\(Self.bytes(received)) of \(Self.bytes(total)) (\(Int($0 * 100))%)" } ?? "\(Self.bytes(received)) so far"
                    self.onDownload(PageDownload(id: id, stage: .receiving, line: "Downloading \(file.lastPathComponent), \(so)", fraction: fraction, cancel: self.canceller(id)))
                }
            }
            return
        }
        saving[id] = nil
        progressTold[id] = nil
        var said: String
        var saved: URL?
        switch report["state"] as? String {
        case "complete":
            Self.reservedFiles.remove(file)
            saved = file
            do {
                try Self.quarantine(file, from: report["url"] as? String, origin: wanted)
                said = "Saved \(file.lastPathComponent) in Downloads."
            } catch {
                NSLog("Varnick: couldn't mark a download as downloaded: \(error.localizedDescription)")
                said = "Saved \(file.lastPathComponent) in Downloads, but macOS wouldn't mark it as downloaded."
            }
        case "cancelled":
            Self.discard(file)
            said = "Cancelled the download of \(file.lastPathComponent)."
        default:
            Self.discard(file)
            let reason = (report["reason"] as? String).map { $0.replacingOccurrences(of: "_", with: " ").lowercased() }
            said = "The download of \(file.lastPathComponent) didn't finish" + (reason.map { $0 == "none" ? "." : " (\($0))." } ?? ".")
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let saved { Self.bounceDownloads(saved) }
                self.onDownload(PageDownload(id: id, stage: .ended, line: said, file: saved))
            }
        }
    }

    nonisolated private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    /// Bounces the Dock's Downloads stack, as Safari does when a download finishes: the Dock listens for this name, with the file's path
    /// (its binary names it on macOS 26.5; the bounce itself wasn't seen there, 2026-12-13).
    private static func bounceDownloads(_ file: URL) {
        DistributedNotificationCenter.default().post(name: Notification.Name("com.apple.DownloadFileFinished"), object: file.path)
    }

    /// A free name in Downloads for what the page suggested, with no folder in it, made empty so no other download takes it: the engine replaces it.
    nonisolated private static func reserveDownload(named suggested: String) throws -> URL {
        guard let folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else { throw ChromiumFailure("there is no Downloads folder") }
        var name = (suggested as NSString).lastPathComponent
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "download" }
        let stem = (name as NSString).deletingPathExtension, ext = (name as NSString).pathExtension
        for n in 0..<1000 {
            let file = folder.appendingPathComponent(n == 0 ? name : stem + " (\(n))" + (ext.isEmpty ? "" : "." + ext))
            let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL, 0o666)
            if descriptor >= 0 {
                Darwin.close(descriptor)
                return file
            }
            if errno != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        throw ChromiumFailure("every name like it is taken")
    }

    /// Files made for downloads that haven't ended, so the empty ones can be removed at quit.
    private static var reservedFiles: Set<URL> = []

    nonisolated private static func size(of file: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int
    }

    /// The file made for a download that didn't happen goes; one with contents stays. A restart by SIGTERM skips quit, so it leaves those of downloads under way.
    private static func discard(_ file: URL) {
        reservedFiles.remove(file)
        if size(of: file) == 0 { try? FileManager.default.removeItem(at: file) }
    }

    static func discardReservedFiles() {
        for file in reservedFiles { discard(file) }
    }

    /// Marks the file as downloaded from the web, as a browser does, so Gatekeeper checks it when it is opened. The engine doesn't, and a mark set
    /// on the reserved file is lost when the engine replaces it (harness, 2026-11-13), so it is set once the download is complete.
    nonisolated private static func quarantine(_ file: URL, from source: String?, origin: String?) throws {
        var properties: [String: Any] = [kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String]
        if let source { properties[kLSQuarantineDataURLKey as String] = source }
        if let origin { properties[kLSQuarantineOriginURLKey as String] = origin }
        try (file as NSURL).setResourceValue(properties, forKey: .quarantinePropertiesKey)
    }

    /// Downloads whose page closed itself get no more reports: each file is marked once the engine has written it (it is empty until then),
    /// checked every 2 s for 10 minutes, and removed if still empty then. Their notes, where a pane is left to show them, follow the file.
    private static func watchForWrites(_ files: [String: URL], origin: String?, told: @escaping (PageDownload) -> Void) {
        guard !files.isEmpty else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for (id, file) in files {
                    told(PageDownload(id: id, stage: .started, line: "Downloading \(file.lastPathComponent). Its page closed, so there is no progress to show."))
                }
            }
        }
        var left = files, checks = 0
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { timer in
            MainActor.assumeIsolated {
                checks += 1
                left = left.filter { id, file in
                    guard let size = size(of: file) else {
                        told(PageDownload(id: id, stage: .ended, line: "\(file.lastPathComponent) is no longer in Downloads."))
                        return false
                    }
                    guard size > 0 else { return true }
                    reservedFiles.remove(file)
                    try? quarantine(file, from: nil, origin: origin)
                    bounceDownloads(file)
                    told(PageDownload(id: id, stage: .ended, line: "Saved \(file.lastPathComponent) in Downloads.", file: file))
                    return false
                }
                guard left.isEmpty || checks >= 300 else { return }
                timer.invalidate()
                for (id, file) in left {
                    discard(file)
                    told(PageDownload(id: id, stage: .ended, line: "The download of \(file.lastPathComponent) didn't finish in 10 minutes."))
                }
            }
        }
    }

    nonisolated private static func object(_ json: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    }

    /// An engine callback's work on the next turn of the main queue, skipped for a page closed meanwhile; not for a loop, which that turn would
    /// run inside the pump's wait.
    nonisolated private static func later(_ data: UnsafeMutableRawPointer, _ work: @escaping @MainActor (ChromiumPage) -> Void) {
        // Held strongly by the block until it runs, so a pane closed meanwhile is still there to say it is closed.
        let page = Unmanaged<ChromiumPage>.fromOpaque(data).takeUnretainedValue()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard !page.closed else { return }
                work(page)
            }
        }
    }

    /// An engine callback's work at once, for what the engine waits on or a view it has freed: the engine's thread is the main one.
    nonisolated private static func now(_ data: UnsafeMutableRawPointer, _ work: @MainActor (ChromiumPage) -> Void) {
        MainActor.assumeIsolated { work(Unmanaged<ChromiumPage>.fromOpaque(data).takeUnretainedValue()) }
    }
}
