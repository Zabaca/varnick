import AppKit
import ObjectiveC
import VarnickPeer

// A diagnostic for the session board's resize cursor over a tab window (ADR 0055, amendments of 2026-12-10; where-it-breaks.md, Windows, "The cursor trace"). Off unless the default
// `cursorTrace` is set when Varnick starts: then nothing here is installed, no timer runs and no file is made. On, it writes `~/Library/Logs/Varnick-cursor-trace.log` while the board's overlay
// is up and the pointer is within `reach` of its frame. It writes class names, window kinds, numbers, short image hashes and symbol names, never a title, a path, a URL or any text of a pane.
// It changes nothing the app does: every swizzled method calls the original, every read is one that AppKit allows at that point.
//
// What it is for: the board's resize cursor is hard to get where the board lies over a tab window. Case A: the overlay gets no pointer moves at the edge, so the band never asks for the
// cursor. Case B: the band asks and another cursor follows. The log tells them apart (where-it-breaks.md says how to read it).
//
// It also writes, whether the board is up or not, the lines that start with `tab` (2026-12-13): the pane grip appearing and going, the pane's hover, the pointer events a tab window gets
// and the keyboard and activation changes around them, for the grip that does not show on hover or goes at a click.

/// All of its state is the main thread's; a swizzled method called from another thread only forwards.
enum CursorTrace {
    /// The default that turns it on: `defaults write com.zabaca.varnick cursorTrace -bool YES`, read once, in `start()`.
    static let defaultsKey = "cursorTrace"
    /// How far outside the overlay's frame the pointer is still traced, so the approach to an edge is seen.
    private static let reach = 40.0
    private static let byteCap = 16 * 1024 * 1024
    /// How long a run of identical lines may sit unwritten before the timer ends it, so a log read while the app runs is up to date.
    private static let repeatIdle = 500.0

    nonisolated(unsafe) private static var on = false
    nonisolated(unsafe) private static var stopped = false
    nonisolated(unsafe) private static var written = 0
    nonisolated(unsafe) private static var origin: UInt64 = 0
    nonisolated(unsafe) private static var handle: FileHandle?
    private static let queue = DispatchQueue(label: "varnick.cursor-trace")
    /// The line last written and how many identical ones followed it, which are counted, not written, until the run ends.
    nonisolated(unsafe) private static var run: (text: String, repeats: Int, first: Double, last: Double)?

    nonisolated(unsafe) private static weak var overlay: NSWindow?
    nonisolated(unsafe) private static var boardUp = false
    nonisolated(unsafe) private static var timer: Timer?
    nonisolated(unsafe) private static var zone = Zone.outside
    /// The cursor the band last set and has not given back; the sampler compares the system's cursor with it.
    nonisolated(unsafe) private static var bandCursor: NSCursor?
    /// Set while this file reads cursors or windows, so a swizzled method it reaches is not logged as the app's.
    nonisolated(unsafe) private static var readingOwnState = false

    private enum Zone: String { case outside, near, band }

    /// Where the pointer is against the overlay: in the overlay's coordinates, in which zone and on which edges of the band.
    private struct Place {
        let point: NSPoint
        let zone: Zone
        let edges: BoardEdges.Edge?
    }

    // MARK: Start

    /// Reads the default and, if it is on, opens the file and swizzles. Called once, at launch, before the app's windows exist.
    @MainActor static func start() {
        guard UserDefaults.standard.bool(forKey: defaultsKey) else { return }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Varnick-cursor-trace.log")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Truncated at launch, owner-only.
        guard FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600]),
              let opened = try? FileHandle(forWritingTo: url) else { return }
        handle = opened
        origin = DispatchTime.now().uptimeNanoseconds
        on = true
        let stamp = LaunchSnapshot.runningStamp.map { "build \($0.short)\($0.dirty ? " (dirty)" : "")" } ?? "build unstamped"
        emit("trace on; \(ProcessInfo.processInfo.operatingSystemVersionString); \(stamp); times are ms since launch; tracing while the board's overlay is up and the pointer is within \(Int(reach)) pt of it; cap \(byteCap / 1024 / 1024) MB; identical lines in a row are counted")
        installSwizzles()
        watchWindows()
    }

    // MARK: Hooks from the app

    /// The board's overlay has its band: the board is up (`SearchOverlayWindow.showBand`, which runs before the frame is set: `boardFrame` says it). A band set again with the board up shows as closed, then opened.
    static func boardOpened(_ window: NSWindow) {
        guard on, !boardUp else { return }
        boardUp = true
        overlay = window
        zone = .outside
        emit("board overlay opened")
        // The timer is the only way to see the pointer in the band when no pointer event comes (case A), so it runs while the board is up and does work only near it.
        let tick = Timer(timeInterval: 0.1, repeats: true) { _ in CursorTrace.tick() }
        RunLoop.main.add(tick, forMode: .common)
        timer = tick
    }

    /// The overlay left the board's content or went away.
    static func boardClosed() {
        guard on, boardUp else { return }
        boardUp = false
        timer?.invalidate()
        timer = nil
        bandCursor = nil
        emit("board overlay closed")
        endRun()
    }

    /// The overlay's frame, once it is set (`presentOverlay`) and after a drag of the band ends.
    static func boardFrame(_ window: NSWindow, _ when: String) {
        guard on, boardUp, Thread.isMainThread else { return }
        let frame = window.frame
        emit("board frame size=\(num(frame.width))x\(num(frame.height)) at=(\(num(frame.minX)),\(num(frame.minY))) \(when)")
    }

    /// Every event `VarnickApplication.sendEvent` is given, after the shield has been asked: only a pointer event near the board is written. (`RunLoopGate.handle` eats some events before this.)
    static func pointer(_ event: NSEvent, dropped: Bool) {
        guard let (name, place) = traced(event) else { return }
        readingOwnState = true
        defer { readingOwnState = false }
        var line = "ev \(name) to=\(describe(event.window))"
        if event.type.isMovement {
            line += " ptr=\(point(place.point)) band=\(edgeNames(place.edges)) shield=\(dropped ? "dropped" : "passed")"
        }
        // `trackingArea` raises on any other event, a mouse move included.
        if event.type == .mouseEntered || event.type == .mouseExited || event.type == .cursorUpdate, let area = event.trackingArea {
            line += " area=\(owner(of: area)) opts=\(options(of: area))"
        }
        // The overlay's own reading of the point, which the band uses, against the one from the screen above.
        if event.type == .mouseMoved, event.window === overlay { line += " loc=\(point(event.locationInWindow))" }
        emit(line)
        if event.type == .mouseMoved, place.zone == .band { emit("state " + stateFields()) }
    }

    /// What `SearchOverlayWindow.sendEvent` did with a pointer event addressed to it (an event the band took goes no further).
    static func overlayGot(_ event: NSEvent, bandOn: Bool, took: Bool) {
        guard let (name, _) = traced(event) else { return }
        emit("overlay.sendEvent \(name) band=\(bandOn ? "on" : "off") took=\(took ? "yes" : "no")")
    }

    /// The band set `cursor` (`SearchOverlayWindow.takeCursor`).
    static func bandSet(_ cursor: NSCursor, edges: BoardEdges.Edge) {
        guard on else { return }
        bandCursor = cursor
        guard boardUp else { return }
        readingOwnState = true
        defer { readingOwnState = false }
        emit("band took \(label(of: cursor)) edge=\(edgeNames(edges))")
    }

    /// The band gave the cursor back (`SearchOverlayWindow.giveCursorBack`, when it held one).
    static func bandGaveBack() {
        guard on else { return }
        bandCursor = nil
        guard boardUp else { return }
        emit("band gave back (arrow set, cursor rects reset)")
    }

    // MARK: The pane grip (2026-12-13)

    /// A line about the pane grip or the pointer in a tab window, written whenever the trace is on, with the board up or not: the grip that does not show on hover, or goes at a click
    /// (where-it-breaks.md, Windows, "The pane grip's trace"). `text` is built only when the trace is on.
    static func grip(_ text: @autoclosure () -> String) {
        guard on else { return }
        emit("tab " + text())
    }

    /// Whether the app is active and which window has the keyboard, in the words the rest of the trace uses.
    static func focusFields() -> String {
        "appActive=\(NSApp.isActive ? "yes" : "no") keyWindow=\(describe(NSApp.keyWindow))"
    }

    /// A pointer event addressed to a tab window, as `VarnickApplication.sendEvent` has it after the shield was asked: its kind, whether the window has the keyboard, and for an
    /// enter, exit or cursor update the tracking area's owner and options (what SwiftUI's hover is made of). A move carries nothing else, so a run of them is one counted line.
    static func tabPointer(_ event: NSEvent, dropped: Bool) {
        guard on, Thread.isMainThread, let window = event.window as? TabWindow, let name = event.type.traceName else { return }
        readingOwnState = true
        defer { readingOwnState = false }
        var line = "ev \(name) to=tab#\(window.windowNumber) key=\(window.isKeyWindow ? "yes" : "no") appActive=\(NSApp.isActive ? "yes" : "no") shield=\(dropped ? "dropped" : "passed")"
        if event.type == .mouseEntered || event.type == .mouseExited || event.type == .cursorUpdate, let area = event.trackingArea {
            line += " area=\(owner(of: area)) opts=\(options(of: area))"
        }
        emit("tab " + line)
    }

    /// The app's and the tab windows' own changes of state, written as they happen: who became key or resigned, the app active or not, a window ordered in or out or covered.
    @MainActor private static func watchWindows() {
        let center = NotificationCenter.default
        for (name, text) in [(NSApplication.didBecomeActiveNotification, "app became active"), (NSApplication.didResignActiveNotification, "app resigned active")] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in grip("\(text) \(focusFields())") }
        }
        let windowEvents: [(Notification.Name, String)] = [(NSWindow.didBecomeKeyNotification, "became key"), (NSWindow.didResignKeyNotification, "resigned key"),
                                                           (NSWindow.didChangeOcclusionStateNotification, "occlusion changed"), (NSWindow.willCloseNotification, "closing")]
        for (name, text) in windowEvents {
            center.addObserver(forName: name, object: nil, queue: .main) { note in
                guard let window = note.object as? NSWindow, window is TabWindow || window is SearchOverlayWindow else { return }
                grip("window \(describe(window))#\(window.windowNumber) \(text) visible=\(window.isVisible ? "yes" : "no") onScreen=\(window.occlusionState.contains(.visible) ? "yes" : "no") \(focusFields())")
            }
        }
    }

    // MARK: The timer

    private static func tick() {
        guard on, boardUp, let overlay else { return }
        if let run, run.repeats > 0, now() - run.last > repeatIdle { endRun() }
        guard overlay.isVisible else {
            zone = .outside
            return
        }
        readingOwnState = true
        defer { readingOwnState = false }
        let here = place(in: overlay)
        let next = here?.zone ?? .outside
        if next != zone {
            emit("zone \(zone.rawValue) -> \(next.rawValue)\(here.map { " ptr=\(point($0.point)) band=\(edgeNames($0.edges))" } ?? "")")
            zone = next
        }
        guard next == .band, let here else { return }
        // In case A no move arrives, so the state a move would have written comes with every sample.
        var line = "sample edge=\(edgeNames(here.edges)) " + stateFields()
        if let held = bandCursor {
            let system = NSCursor.currentSystem
            line += " band=\(label(of: held)) system=\(system.map { label(of: $0) } ?? "nil")"
            if let system, !sameCursor(system, held) {
                line += " system cursor is not the band's\(system.hotSpot == held.hotSpot && system.image.size == held.image.size ? " (same hot spot and size, image differs)" : "")"
            }
        } else {
            line += " band=none"
        }
        emit(line)
    }

    // MARK: Reading

    private static func place(in window: NSWindow) -> Place? {
        let pointer = NSEvent.mouseLocation
        let frame = window.frame
        guard frame.insetBy(dx: -reach, dy: -reach).contains(pointer) else { return nil }
        let point = NSPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY)
        let edges = BoardEdges.hit(at: (point.x, point.y), width: frame.width, height: frame.height, radius: Theme.corner)
        return Place(point: point, zone: edges == nil ? .near : .band, edges: edges)
    }

    /// The event's name and where the pointer is, when it is a pointer event the trace writes: the board is up and the pointer is within reach of it.
    private static func traced(_ event: NSEvent) -> (name: String, place: Place)? {
        guard on, boardUp, Thread.isMainThread, let name = event.type.traceName, let overlay, overlay.isVisible,
              let here = place(in: overlay), here.zone != .outside else { return nil }
        return (name, here)
    }

    /// What may explain a miss: whether the overlay and the app have the keyboard, who is on top at the pointer, and the cursor the app has.
    private static func stateFields() -> String {
        guard let overlay else { return "overlay=nil" }
        let key = NSApp.keyWindow
        return "overlayKey=\(overlay.isKeyWindow ? "yes" : "no") appActive=\(NSApp.isActive ? "yes" : "no") keyWindow=\(key.map { "\(type(of: $0))" } ?? "none") topmost=\(topmost()) current=\(label(of: NSCursor.current))"
    }

    /// The topmost window at the pointer, as the window server has it.
    private static func topmost() -> String {
        let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard number > 0 else { return "none" }
        return NSApp.window(withWindowNumber: number).map { describe($0) } ?? "other-app"
    }

    private static func describe(_ window: NSWindow?) -> String {
        guard let window else { return "none" }
        let kind = window is SearchOverlayWindow ? "overlay" : window is TabWindow ? "tab" : "other"
        return "\(kind)(\(type(of: window)),L\(window.level.rawValue))"
    }

    private static func owner(of area: NSTrackingArea) -> String {
        guard let owner = area.owner else { return "nil" }
        return "\(type(of: owner))"
    }

    private static func options(of area: NSTrackingArea) -> String {
        let names: [(NSTrackingArea.Options, String)] = [
            (.mouseEnteredAndExited, "enteredExited"), (.mouseMoved, "moved"), (.cursorUpdate, "cursorUpdate"), (.activeWhenFirstResponder, "activeFirstResponder"),
            (.activeInKeyWindow, "activeKey"), (.activeInActiveApp, "activeApp"), (.activeAlways, "activeAlways"), (.assumeInside, "assumeInside"),
            (.inVisibleRect, "inVisibleRect"), (.enabledDuringMouseDrag, "duringDrag"),
        ]
        let set = names.filter { area.options.contains($0.0) }.map(\.1)
        return set.isEmpty ? "none" : set.joined(separator: ",")
    }

    private static func edgeNames(_ edges: BoardEdges.Edge?) -> String {
        guard let edges, !edges.isEmpty else { return "-" }
        return [(BoardEdges.Edge.left, "left"), (.right, "right"), (.top, "top"), (.bottom, "bottom")].filter { edges.contains($0.0) }.map(\.1).joined(separator: "+")
    }

    private static func num(_ value: CGFloat) -> String { String(format: "%.1f", Double(value)) }
    private static func point(_ point: NSPoint) -> String { "(\(num(point.x)),\(num(point.y)))" }

    // MARK: Cursors

    nonisolated(unsafe) private static var hashKey: UInt8 = 0

    /// A short hash of the cursor's image data, made once per cursor object: two cursors with the same hot spot and size can still be different cursors. "none" for a cursor with no image data.
    private static func imageHash(_ cursor: NSCursor) -> String {
        if let cached = objc_getAssociatedObject(cursor, &hashKey) as? String { return cached }
        var text = "none"
        if let data = cursor.image.tiffRepresentation {
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            for byte in data { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
            text = String(format: "%08x", UInt32(truncatingIfNeeded: hash ^ (hash >> 32)))
        }
        objc_setAssociatedObject(cursor, &hashKey, text, .OBJC_ASSOCIATION_RETAIN)
        return text
    }

    /// The standard cursors by name, made once: a cursor from the system is rarely the same object as `NSCursor.arrow`, so it is named by its image.
    private static let known: [(name: String, cursor: NSCursor, hash: String)] = {
        var list: [(String, NSCursor)] = [
            ("arrow", .arrow), ("iBeam", .iBeam), ("crosshair", .crosshair), ("closedHand", .closedHand), ("openHand", .openHand), ("pointingHand", .pointingHand),
            ("resizeLeft", .resizeLeft), ("resizeRight", .resizeRight), ("resizeLeftRight", .resizeLeftRight), ("resizeUp", .resizeUp), ("resizeDown", .resizeDown),
            ("resizeUpDown", .resizeUpDown), ("disappearingItem", .disappearingItem), ("operationNotAllowed", .operationNotAllowed), ("dragLink", .dragLink),
            ("dragCopy", .dragCopy), ("contextualMenu", .contextualMenu), ("iBeamVertical", .iBeamCursorForVerticalLayout),
        ]
        if #available(macOS 15.0, *) {
            list += [("columnResize", .columnResize), ("rowResize", .rowResize), ("zoomIn", .zoomIn), ("zoomOut", .zoomOut)]
            let corners: [(String, NSCursor.FrameResizePosition)] = [("topLeft", .topLeft), ("topRight", .topRight), ("bottomLeft", .bottomLeft), ("bottomRight", .bottomRight),
                                                                      ("top", .top), ("bottom", .bottom), ("left", .left), ("right", .right)]
            list += corners.map { ("frameResize.\($0.0)", NSCursor.frameResize(position: $0.1, directions: .all)) }
        }
        return list.map { ($0.0, $0.1, imageHash($0.1)) }
    }()

    /// A standard cursor's name; any other by its class and image size.
    private static func name(of cursor: NSCursor) -> String {
        if let match = known.first(where: { $0.cursor === cursor }) { return match.name }
        let hash = imageHash(cursor)
        if hash != "none", let match = known.first(where: { $0.hash == hash }) { return match.name }
        let size = cursor.image.size
        return "\(type(of: cursor))(\(num(size.width))x\(num(size.height)) hot \(point(cursor.hotSpot)))"
    }

    /// The name and the image's hash, so a reader can tell two cursors of one name apart, or the same cursor under two names.
    private static func label(of cursor: NSCursor) -> String { "\(name(of: cursor))#\(imageHash(cursor))" }

    /// Whether two cursors look the same: the hot spot, the image's size and its data (a cursor the system hands back is not the object that was set).
    private static func sameCursor(_ a: NSCursor, _ b: NSCursor) -> Bool {
        a === b || (a.hotSpot == b.hotSpot && a.image.size == b.image.size && imageHash(a) == imageHash(b))
    }

    // MARK: Writing

    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000 }

    /// A line identical to the one before it is counted and written when the run ends (`endRun`), so a cursor set on every move cannot fill the cap before the moment that matters.
    private static func emit(_ text: String) {
        guard on, !stopped, Thread.isMainThread else { return }
        let time = now()
        if var same = run, same.text == text {
            same.repeats += 1
            same.last = time
            run = same
            return
        }
        endRun()
        run = (text, 0, time, time)
        append(time, text)
    }

    /// Writes the count of the identical lines that followed the last one, if there were any.
    private static func endRun() {
        guard let same = run else { return }
        run = nil
        if same.repeats > 0 { append(same.last, "(the line above repeated \(same.repeats) more times since \(String(format: "%.1f", same.first)))") }
    }

    private static func append(_ time: Double, _ text: String) {
        guard !stopped else { return }
        let line = String(format: "%10.1f ", time) + text + "\n"
        written += line.utf8.count
        if written > byteCap {
            stopped = true
            write(String(format: "%10.1f ", time) + "trace stopped: the \(byteCap / 1024 / 1024) MB cap is reached\n")
            return
        }
        write(line)
    }

    private static func write(_ line: String) {
        guard let handle, let data = line.data(using: .utf8) else { return }
        queue.async { try? handle.write(contentsOf: data) }
    }

    // MARK: Swizzles

    private static func installSwizzles() {
        hook(NSCursor.self, "set") { cursor in cursorCall("-[NSCursor set]", cursor as? NSCursor) }
        hook(NSCursor.self, "push") { cursor in cursorCall("-[NSCursor push]", cursor as? NSCursor) }
        hook(NSCursor.self, "pop") { cursor in cursorCall("-[NSCursor pop]", cursor as? NSCursor) }
        hook(NSCursor.self, "pop", classMethod: true) { _ in cursorCall("+[NSCursor pop]", nil) }
        hook(NSCursor.self, "hide", classMethod: true) { _ in cursorCall("+[NSCursor hide]", nil) }
        hook(NSCursor.self, "unhide", classMethod: true) { _ in cursorCall("+[NSCursor unhide]", nil) }
        hookFlag(NSCursor.self, "setHiddenUntilMouseMoves:") { flag in cursorCall("+[NSCursor setHiddenUntilMouseMoves:\(flag ? "YES" : "NO")]", nil) }
        for selector in ["resetCursorRects", "discardCursorRects", "disableCursorRects", "enableCursorRects"] {
            hook(NSWindow.self, selector) { window in rectCall("NSWindow.\(selector)", window: window as? NSWindow, view: nil, cursor: nil) }
        }
        hookWithObject(NSWindow.self, "invalidateCursorRectsForView:") { window, view in
            rectCall("NSWindow.invalidateCursorRects(for:)", window: window as? NSWindow, view: view as? NSView, cursor: nil)
        }
        hookAddCursorRect()
    }

    /// Whether the app is in the traced place now: only the main thread, and not from this file's own reads.
    private static var traceable: Bool {
        on && boardUp && !readingOwnState && !stopped && Thread.isMainThread && overlay.map { $0.isVisible && place(in: $0) != nil } == true
    }

    private static func cursorCall(_ what: String, _ cursor: NSCursor?) {
        guard traceable else { return }
        readingOwnState = true
        defer { readingOwnState = false }
        var line = what
        if let cursor { line += " cursor=\(label(of: cursor))" }
        line += " from: " + stack()
        emit(line)
    }

    private static func rectCall(_ what: String, window: NSWindow?, view: NSView?, cursor: NSCursor?, rect: NSRect? = nil) {
        guard traceable else { return }
        readingOwnState = true
        defer { readingOwnState = false }
        var line = what + " win=\(describe(window))"
        if let window, let overlay { line += " beneath=\(window.level.rawValue < overlay.level.rawValue ? "yes" : "no")" }
        if let view { line += " view=\(type(of: view))" }
        if let cursor { line += " cursor=\(label(of: cursor))" }
        if let rect {
            // The rect is in the view's own coordinates: the window's say where it lies against the board.
            let inWindow = view?.convert(rect, to: nil) ?? rect
            line += " rect=\(num(inWindow.width))x\(num(inWindow.height)) at=\(point(inWindow.origin)) in the window"
        }
        emit(line)
    }

    /// The first ten frames beyond this file's own, each as `module!symbol` (Swift's demangled). A frame outside Varnick keeps `+offset`: a stripped image, as the
    /// Chromium engine's is, names its frames after the image or the nearest export, and the offset is what shows that. No address.
    private static func stack() -> String {
        var frames: [String] = []
        for frame in Thread.callStackSymbols {
            // "index  module  address  symbol + offset": a module's name may hold a space, so it is what lies between the index and the address.
            let tokens = frame.split(separator: " ", omittingEmptySubsequences: true)
            guard tokens.count > 3, let at = tokens.indices.dropFirst().first(where: { tokens[$0].hasPrefix("0x") }), at + 1 < tokens.count else { continue }
            let module = tokens[1..<at].joined(separator: " ")
            var symbol = tokens[(at + 1)...].joined(separator: " ")
            var offset = ""
            if let plus = symbol.range(of: " + ", options: .backwards) {
                offset = String(symbol[plus.upperBound...])
                symbol = String(symbol[..<plus.lowerBound])
            }
            if symbol.hasPrefix("0x") { symbol = "?" } else if symbol.hasPrefix("$s") || symbol.hasPrefix("_$s") { symbol = demangled(symbol) ?? symbol }
            // Swift's thunks between a block and its closure are no one's, and this file's own frames and the block's trampoline come first.
            if symbol.hasPrefix("reabstraction thunk") || symbol.contains("reabstraction thunk helper") { continue }
            if frames.isEmpty, symbol.contains("CursorTrace") || symbol.hasPrefix("__") || symbol.contains("block_invoke") || symbol.contains("lockTrampoline") { continue }
            let shown = symbol.count > 110 ? String(symbol.prefix(110)) + "..." : symbol
            frames.append(module + "!" + shown + (module != "Varnick" && !offset.isEmpty ? "+" + offset : ""))
            if frames.count == 10 { break }
        }
        return frames.joined(separator: " < ")
    }

    private static func demangled(_ symbol: String) -> String? {
        symbol.withCString { raw in
            guard let out = swiftDemangle(raw, strlen(raw), nil, nil, 0) else { return nil }
            defer { free(out) }
            return String(cString: out)
        }
    }

    private typealias Plain = @convention(c) (AnyObject, Selector) -> Void

    private static func findMethod(_ cls: AnyClass, _ name: String, classMethod: Bool) -> Method? {
        let selector = NSSelectorFromString(name)
        guard let found = classMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector) else {
            emit("could not hook \(name): no such method")
            return nil
        }
        return found
    }

    /// Replaces `name`'s implementation (a method with no argument and no result) with one that runs `before`, then the original.
    private static func hook(_ cls: AnyClass, _ name: String, classMethod: Bool = false, before: @escaping (AnyObject) -> Void) {
        guard let method = findMethod(cls, name, classMethod: classMethod) else { return }
        let selector = NSSelectorFromString(name)
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { receiver in
            before(receiver)
            original(receiver, selector)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// The same for a class method with one BOOL argument.
    private static func hookFlag(_ cls: AnyClass, _ name: String, before: @escaping (Bool) -> Void) {
        typealias WithFlag = @convention(c) (AnyObject, Selector, Bool) -> Void
        guard let method = findMethod(cls, name, classMethod: true) else { return }
        let selector = NSSelectorFromString(name)
        let original = unsafeBitCast(method_getImplementation(method), to: WithFlag.self)
        let block: @convention(block) (AnyObject, Bool) -> Void = { receiver, flag in
            before(flag)
            original(receiver, selector, flag)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    /// The same for an instance method with one object argument, which ObjC may pass as nil.
    private static func hookWithObject(_ cls: AnyClass, _ name: String, before: @escaping (AnyObject, AnyObject?) -> Void) {
        typealias WithObject = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        guard let method = findMethod(cls, name, classMethod: false) else { return }
        let selector = NSSelectorFromString(name)
        let original = unsafeBitCast(method_getImplementation(method), to: WithObject.self)
        let block: @convention(block) (AnyObject, AnyObject?) -> Void = { receiver, object in
            before(receiver, object)
            original(receiver, selector, object)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookAddCursorRect() {
        // The cursor is Optional in both: a nil from ObjC would arrive as a null in a non-Optional parameter and crash on first use.
        typealias Add = @convention(c) (AnyObject, Selector, NSRect, NSCursor?) -> Void
        guard let method = findMethod(NSView.self, "addCursorRect:cursor:", classMethod: false) else { return }
        let selector = NSSelectorFromString("addCursorRect:cursor:")
        let original = unsafeBitCast(method_getImplementation(method), to: Add.self)
        let block: @convention(block) (AnyObject, NSRect, NSCursor?) -> Void = { receiver, rect, cursor in
            let view = receiver as? NSView
            rectCall("NSView.addCursorRect", window: view?.window, view: view, cursor: cursor, rect: rect)
            original(receiver, selector, rect, cursor)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
}

@_silgen_name("swift_demangle")
private func swiftDemangle(_ mangled: UnsafePointer<CChar>?, _ length: Int, _ output: UnsafeMutablePointer<CChar>?, _ outputLength: UnsafeMutablePointer<Int>?, _ flags: UInt32) -> UnsafeMutablePointer<CChar>?

private extension NSEvent.EventType {
    /// The pointer events the trace writes, by name; nil for every other event.
    var traceName: String? {
        switch self {
        case .mouseMoved: "mouseMoved"
        case .mouseEntered: "mouseEntered"
        case .mouseExited: "mouseExited"
        case .cursorUpdate: "cursorUpdate"
        case .leftMouseDown: "leftMouseDown"
        case .leftMouseDragged: "leftMouseDragged"
        case .leftMouseUp: "leftMouseUp"
        case .rightMouseDown: "rightMouseDown"
        case .rightMouseDragged: "rightMouseDragged"
        case .rightMouseUp: "rightMouseUp"
        default: nil
        }
    }

    /// The events that move or show the pointer, which carry its place; a click or drag is written by its type and window alone.
    var isMovement: Bool { [.mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate].contains(self) }
}
