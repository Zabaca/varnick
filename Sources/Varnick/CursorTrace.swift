import AppKit
import ObjectiveC
import VarnickPeer

// A diagnostic for the session board's resize cursor over a tab window (ADR 0055, amendments of 2026-12-10; where-it-breaks.md, Windows, "The cursor trace"). Off unless the default
// `cursorTrace` is set when Varnick starts: then nothing here is installed, no timer runs and no file is made. On, it writes `~/Library/Logs/Varnick-cursor-trace.log` while the board's overlay
// is up and the pointer is within `reach` of its frame. It writes class names, window kinds, numbers and symbol names, never a title, a path, a URL or any text of a pane. It changes nothing
// the app does: every swizzled method calls the original, every read is one that AppKit allows at that point.

/// All of its state is the main thread's; a swizzled method called from another thread only forwards.
enum CursorTrace {
    /// The default that turns it on: `defaults write com.zabaca.varnick cursorTrace -bool YES`, read once, in `start()`.
    static let defaultsKey = "cursorTrace"
    /// How far outside the overlay's frame the pointer is still traced, so the approach to an edge is seen.
    private static let reach = 40.0
    private static let byteCap = 4 * 1024 * 1024

    nonisolated(unsafe) private static var on = false
    nonisolated(unsafe) private static var stopped = false
    nonisolated(unsafe) private static var written = 0
    nonisolated(unsafe) private static var origin: UInt64 = 0
    nonisolated(unsafe) private static var handle: FileHandle?
    private static let queue = DispatchQueue(label: "varnick.cursor-trace")

    nonisolated(unsafe) private static weak var overlay: NSWindow?
    nonisolated(unsafe) private static var boardUp = false
    nonisolated(unsafe) private static var timer: Timer?
    nonisolated(unsafe) private static var zone = Zone.outside
    /// The cursor the band last set and has not given back; the sampler compares the system's cursor with it.
    nonisolated(unsafe) private static var bandCursor: NSCursor?
    /// Set while this file reads cursors or windows, so a swizzled method it reaches is not logged as the app's.
    nonisolated(unsafe) private static var inside = false

    private enum Zone: String { case outside, near, band }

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
        emit("trace on; times are ms since launch; tracing while the board's overlay is up and the pointer is within \(Int(reach)) pt of it; cap \(byteCap / 1024 / 1024) MB")
        installSwizzles()
    }

    // MARK: Hooks from the app

    /// The board's overlay has its band: the board is up (`SearchOverlayWindow.showBand`).
    static func boardOpened(_ window: NSWindow) {
        guard on, !boardUp else { return }
        boardUp = true
        overlay = window
        zone = .outside
        let frame = window.frame
        emit("board overlay opened size=\(num(frame.width))x\(num(frame.height)) at=(\(num(frame.minX)),\(num(frame.minY)))")
        // The timer is the only way to see the pointer in the band when no pointer event comes, which is case A, so it runs while the board is up and does work only near it.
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
    }

    /// Every event `VarnickApplication.sendEvent` is given, after the shield has been asked: only a pointer event near the board is written.
    static func pointer(_ event: NSEvent, dropped: Bool) {
        guard on, boardUp, Thread.isMainThread else { return }
        let kind: String
        switch event.type {
        case .mouseMoved: kind = "mouseMoved"
        case .mouseEntered: kind = "mouseEntered"
        case .mouseExited: kind = "mouseExited"
        case .cursorUpdate: kind = "cursorUpdate"
        default: return
        }
        guard let overlay, overlay.isVisible, let local = local(in: overlay), local.zone != .outside else { return }
        inside = true
        defer { inside = false }
        var line = "ev \(kind) to=\(describe(event.window)) ptr=\(point(local.point)) band=\(edgeNames(local.edges)) shield=\(dropped ? "dropped" : "passed")"
        // `trackingArea` raises on any other event, a mouse move included.
        if event.type != .mouseMoved, let area = event.trackingArea {
            line += " area=\(owner(of: area)) opts=\(options(of: area))"
        }
        // The overlay's own reading of the point, which the band uses, against the one from the screen above.
        if event.type == .mouseMoved, event.window === overlay { line += " loc=\(point(event.locationInWindow))" }
        emit(line)
        if event.type == .mouseMoved, local.zone == .band { emit(state()) }
    }

    /// What `SearchOverlayWindow.sendEvent` did with a pointer event addressed to it (an event the band took goes no further).
    static func overlayGot(_ event: NSEvent, bandOn: Bool, took: Bool) {
        guard on, boardUp, Thread.isMainThread else { return }
        switch event.type {
        case .mouseMoved, .mouseEntered, .mouseExited, .cursorUpdate:
            guard let overlay, overlay.isVisible, let local = local(in: overlay), local.zone != .outside else { return }
            emit("overlay.sendEvent \(event.type.traceName) band=\(bandOn ? "on" : "off") took=\(took ? "yes" : "no")")
        default: return
        }
    }

    /// The band set `cursor` (`SearchOverlayWindow.takeCursor`).
    static func bandSet(_ cursor: NSCursor, edges: BoardEdges.Edge) {
        guard on else { return }
        bandCursor = cursor
        guard boardUp else { return }
        inside = true
        defer { inside = false }
        emit("band took \(name(of: cursor)) edge=\(edgeNames(edges))")
    }

    /// The band gave the cursor back (`SearchOverlayWindow.giveCursorBack`, when it held one).
    static func bandGaveBack() {
        guard on else { return }
        bandCursor = nil
        guard boardUp else { return }
        emit("band gave back (arrow set, cursor rects reset)")
    }

    // MARK: The timer

    private static func tick() {
        guard on, boardUp, let overlay else { return }
        guard overlay.isVisible else {
            if zone != .outside { zone = .outside }
            return
        }
        inside = true
        defer { inside = false }
        let now = local(in: overlay)
        let next = now?.zone ?? .outside
        if next != zone {
            emit("zone \(zone.rawValue) -> \(next.rawValue)\(now.map { " ptr=\(point($0.point)) band=\(edgeNames($0.edges))" } ?? "")")
            zone = next
        }
        guard next == .band, let now else { return }
        let current = NSCursor.current
        var line = "sample edge=\(edgeNames(now.edges)) current=\(name(of: current)) topmost=\(topmost())"
        if let held = bandCursor {
            let system = NSCursor.currentSystem
            line += " band=\(name(of: held)) system=\(system.map { name(of: $0) } ?? "nil")"
            if let system, !sameCursor(system, held) { line += " system cursor is not the band's" }
        } else {
            line += " band=none"
        }
        emit(line)
    }

    // MARK: Reading

    private static func local(in window: NSWindow) -> (point: NSPoint, zone: Zone, edges: BoardEdges.Edge?)? {
        let pointer = NSEvent.mouseLocation
        let frame = window.frame
        guard frame.insetBy(dx: -reach, dy: -reach).contains(pointer) else { return nil }
        let point = NSPoint(x: pointer.x - frame.minX, y: pointer.y - frame.minY)
        let edges = BoardEdges.hit(at: (point.x, point.y), width: frame.width, height: frame.height, radius: Theme.corner)
        return (point, edges == nil ? .near : .band, edges)
    }

    /// What may explain a miss, at a move in the band.
    private static func state() -> String {
        guard let overlay else { return "state overlay=nil" }
        let key = NSApp.keyWindow
        return "state overlayKey=\(overlay.isKeyWindow ? "yes" : "no") appActive=\(NSApp.isActive ? "yes" : "no") keyWindow=\(key.map { "\(type(of: $0))" } ?? "none") topmost=\(topmost()) current=\(name(of: NSCursor.current))"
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

    /// The standard cursors by name, with their images, made once: a cursor from the system is rarely the same object as `NSCursor.arrow`, so it is named by its image.
    private static let known: [(name: String, cursor: NSCursor, image: Data?)] = {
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
        return list.map { ($0.0, $0.1, $0.1.image.tiffRepresentation) }
    }()

    /// A standard cursor's name; any other by its class and image size.
    private static func name(of cursor: NSCursor) -> String {
        if let match = known.first(where: { $0.cursor === cursor }) { return match.name }
        if let image = cursor.image.tiffRepresentation, let match = known.first(where: { $0.image == image }) { return match.name }
        let size = cursor.image.size
        return "\(type(of: cursor))(\(num(size.width))x\(num(size.height)) hot \(point(cursor.hotSpot)))"
    }

    /// Whether two cursors look the same: the hot spot and the image's size (a cursor the system hands back is not the object that was set).
    private static func sameCursor(_ a: NSCursor, _ b: NSCursor) -> Bool {
        a === b || (a.hotSpot == b.hotSpot && a.image.size == b.image.size)
    }

    // MARK: Writing

    private static func emit(_ text: String) {
        guard on, !stopped, Thread.isMainThread else { return }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - origin) / 1_000_000
        let line = String(format: "%10.1f ", elapsed) + text + "\n"
        written += line.utf8.count
        if written > byteCap {
            stopped = true
            write("\(String(format: "%10.1f ", elapsed))trace stopped: the \(byteCap / 1024 / 1024) MB cap is reached\n")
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
        hook(NSWindow.self, "resetCursorRects") { window in rectCall("NSWindow.resetCursorRects", window: window as? NSWindow, view: nil, cursor: nil) }
        hook(NSWindow.self, "discardCursorRects") { window in rectCall("NSWindow.discardCursorRects", window: window as? NSWindow, view: nil, cursor: nil) }
        hookWithObject(NSWindow.self, "invalidateCursorRectsForView:") { window, view in
            rectCall("NSWindow.invalidateCursorRects(for:)", window: window as? NSWindow, view: view as? NSView, cursor: nil)
        }
        hookAddCursorRect()
    }

    /// Whether the app is in the traced place now: only the main thread, and not from this file's own reads.
    private static var tracing: Bool {
        on && boardUp && !inside && !stopped && Thread.isMainThread && overlay.map { $0.isVisible && local(in: $0) != nil } == true
    }

    private static func cursorCall(_ what: String, _ cursor: NSCursor?) {
        guard tracing else { return }
        inside = true
        defer { inside = false }
        var line = what
        if let cursor { line += " cursor=\(name(of: cursor))" }
        line += " from: " + stack()
        emit(line)
    }

    private static func rectCall(_ what: String, window: NSWindow?, view: NSView?, cursor: NSCursor?, rect: NSRect? = nil) {
        guard tracing else { return }
        inside = true
        defer { inside = false }
        var line = what + " win=\(describe(window))"
        if let view { line += " view=\(type(of: view))" }
        if let cursor { line += " cursor=\(name(of: cursor))" }
        if let rect { line += " rect=\(num(rect.width))x\(num(rect.height))" }
        emit(line)
    }

    /// The first ten frames beyond this file's own, as symbol names (Swift's demangled), no module, address or offset.
    private static func stack() -> String {
        var names: [String] = []
        for frame in Thread.callStackSymbols {
            let parts = frame.split(separator: " ", omittingEmptySubsequences: true)
            guard parts.count > 3 else { continue }
            // "index module address symbol... + offset"
            var symbol = parts[3...].joined(separator: " ")
            if let plus = symbol.range(of: " + ", options: .backwards) { symbol = String(symbol[..<plus.lowerBound]) }
            if symbol.hasPrefix("0x") || symbol.hasPrefix("$s") || symbol.hasPrefix("_$s") { symbol = demangled(symbol) ?? "?" }
            if names.isEmpty, symbol.contains("CursorTrace") || symbol.hasPrefix("__") || symbol.contains("block_invoke") || symbol == "?" { continue }
            names.append(symbol.count > 110 ? String(symbol.prefix(110)) + "..." : symbol)
            if names.count == 10 { break }
        }
        return names.joined(separator: " < ")
    }

    private static func demangled(_ symbol: String) -> String? {
        symbol.withCString { raw in
            guard let out = swiftDemangle(raw, strlen(raw), nil, nil, 0) else { return nil }
            defer { free(out) }
            return String(cString: out)
        }
    }

    private typealias Plain = @convention(c) (AnyObject, Selector) -> Void

    /// Replaces `name`'s implementation (a method with no argument and no result) with one that runs `before`, then the original.
    private static func hook(_ cls: AnyClass, _ name: String, classMethod: Bool = false, before: @escaping (AnyObject) -> Void) {
        let selector = NSSelectorFromString(name)
        guard let method = classMethod ? class_getClassMethod(cls, selector) : class_getInstanceMethod(cls, selector) else {
            emit("could not hook \(name): no such method")
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: Plain.self)
        let block: @convention(block) (AnyObject) -> Void = { receiver in
            before(receiver)
            original(receiver, selector)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookWithObject(_ cls: AnyClass, _ name: String, before: @escaping (AnyObject, AnyObject?) -> Void) {
        typealias WithObject = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
        let selector = NSSelectorFromString(name)
        guard let method = class_getInstanceMethod(cls, selector) else {
            emit("could not hook \(name): no such method")
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: WithObject.self)
        let block: @convention(block) (AnyObject, AnyObject?) -> Void = { receiver, object in
            before(receiver, object)
            original(receiver, selector, object)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func hookAddCursorRect() {
        typealias Add = @convention(c) (AnyObject, Selector, NSRect, NSCursor) -> Void
        let selector = NSSelectorFromString("addCursorRect:cursor:")
        guard let method = class_getInstanceMethod(NSView.self, selector) else {
            emit("could not hook addCursorRect:cursor:: no such method")
            return
        }
        let original = unsafeBitCast(method_getImplementation(method), to: Add.self)
        let block: @convention(block) (AnyObject, NSRect, NSCursor) -> Void = { receiver, rect, cursor in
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
    var traceName: String {
        switch self {
        case .mouseMoved: "mouseMoved"
        case .mouseEntered: "mouseEntered"
        case .mouseExited: "mouseExited"
        case .cursorUpdate: "cursorUpdate"
        default: "other"
        }
    }
}
