import AppKit
import VarnickPeer

// Shared pages (ADR 0064): a paired Mac or a listed device that shows another machine's tab sees this Mac's own page in a web pane at an outside
// address, and drives it. The page server admits the viewer and passes a fixed set of messages (`PhonePage/sharing.ts`); here they are turned into
// DevTools commands on Varnick's private pipe (`EnginePipe`), for the one page of the pane named. Nothing of a viewer's is logged.

/// A viewer as the page server identified it, checked here against this Mac's own lists for as long as it is connected.
enum SharedViewerIdentity: Equatable {
    case device(String)
    /// A paired Mac, by its full tailnet name.
    case mac(String)

    @MainActor var isListed: Bool {
        switch self {
        case .device(let id): return MacPeerHost().listsDevice(id)
        case .mac(let node):
            TailnetNodes.shared.refreshIfStale()
            return PeerList.saved().contains { PeerProxyAddress.node(ofPeer: $0.address, in: TailnetNodes.shared.nodes)?.dnsName == node }
        }
    }
}

/// The pages being watched, by pane.
@MainActor
final class SharedPages {
    static let shared = SharedPages()

    weak var model: LauncherModel?
    private var socket: SharedPageSocket?
    private var panes: [UUID: SharedPage] = [:]
    private var channels: [ObjectIdentifier: SharedViewer] = [:]
    /// What a connection still being admitted has sent, its size first. Gone when it ends, so none is admitted after that.
    private var arriving: [ObjectIdentifier: [String]] = [:]
    private var timer: Timer?
    private var inputMonitor: Any?
    private var menuObserver: NSObjectProtocol?
    /// Held while anyone watches: an idle Mac stays awake, and macOS doesn't slow a Varnick whose windows are out of sight.
    private var activity: NSObjectProtocol?

    /// Files a viewer sent for a page to upload. A folder goes when its page moves on or closes (`ChromiumPage.uploads`); what a quit leaves, at
    /// quit and at the next launch.
    static var uploadsFolder: URL { SupportFolder.url.appendingPathComponent("shared-uploads", isDirectory: true) }

    func start(model: LauncherModel) {
        self.model = model
        try? FileManager.default.removeItem(at: Self.uploadsFolder)
        guard EnginePipe.shared.isAvailable else { return NSLog("Varnick: pages can't be shared: the engine's pipe couldn't be set up") }
        let socket = SharedPageSocket(
            opened: { [weak self] channel, line in ChromiumPump.shared.afterPump { self?.opened(channel, line) } },
            line: { [weak self] channel, line in ChromiumPump.shared.afterPump { self?.received(channel, line) } },
            ended: { [weak self] channel in ChromiumPump.shared.afterPump { self?.ended(channel) } })
        if let failure = socket.start() { return NSLog("Varnick: pages can't be shared: \(failure)") }
        self.socket = socket
    }

    /// Whether a viewer is at the controls of this pane's page now: what the page opens then (a sign-in window) is the viewer's doing.
    func isDriven(_ pane: UUID) -> Bool { panes[pane]?.isDriven ?? false }

    /// The first line of a connection: which pane, and who is watching.
    private func opened(_ channel: SharedPageSocket.Channel, _ line: String) {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any], let open = object["open"] as? [String: Any],
              let pane = (open["pane"] as? String).flatMap(UUID.init(uuidString:)), let who = open["viewer"] as? [String: Any] else { return channel.close() }
        let identity: SharedViewerIdentity
        switch (who["kind"] as? String, who["id"] as? String, who["node"] as? String) {
        case ("device", let id?, _): identity = .device(id.lowercased())
        case ("mac", _, let node?): identity = .mac(node.lowercased())
        default: return channel.close()
        }
        arriving[ObjectIdentifier(channel)] = []
        Task { @MainActor in
            // The tailnet's names are what a Mac is known by, and nothing may have read them yet.
            _ = await TailnetNodes.shared.current()
            ChromiumPump.shared.afterPump { self.admit(channel, pane: pane, identity: identity) }
        }
    }

    private func admit(_ channel: SharedPageSocket.Channel, pane: UUID, identity: SharedViewerIdentity) {
        guard let early = arriving.removeValue(forKey: ObjectIdentifier(channel)) else { return }
        guard identity.isListed else { return refuse(channel) }
        guard let session = hosted(pane, for: identity) else {
            channel.send(["t": "gone", "reason": "closed"])
            return channel.close()
        }
        if let withheld = Self.withheld(session) {
            channel.send(["t": "gone", "reason": withheld.reason])
            return channel.close()
        }
        let page = panes[pane] ?? SharedPage(session: session)
        panes[pane] = page
        let viewer = SharedViewer(channel: channel, identity: identity, pane: pane)
        channels[ObjectIdentifier(channel)] = viewer
        NSLog("Varnick: a page is shared with \(identity)")
        begin()
        page.add(viewer)
        for line in early { received(channel, line) }
    }

    /// The pane's session, when it is a web page at an outside address in a tab this Mac hosts. The Voice session's tab is a listed device's alone.
    private func hosted(_ pane: UUID, for identity: SharedViewerIdentity) -> ClaudeSession? {
        guard let tab = model?.tabs.first(where: { $0.host == nil && $0.sessions.contains { $0.id == pane } }),
              let session = tab.sessions.first(where: { $0.id == pane }), session.isWeb, !session.isApp else { return nil }
        if case .mac = identity, tab.sessions.contains(where: { $0.record.isVoice }) { return nil }
        return session
    }

    /// Why a page at `address` isn't shown to another machine, nil when it is: only an outside http or https one is (a local one is the port proxy's, and
    /// anything else, a file say, is the host's alone). A pane with no address yet, a blank page and the engine's error page have nothing to keep back.
    static func refusal(of address: String) -> String? {
        if address.isEmpty || address.hasPrefix("about:") || address.hasPrefix("chrome-error:") { return nil }
        // A blob is its page's own content, judged by the page's address.
        let address = address.hasPrefix("blob:") ? String(address.dropFirst(5)) : address
        if PeerProxyAddress.isProxiable(address) { return "local" }
        return isShown(address) ? nil : "private"
    }

    /// Why what the pane shows now isn't a viewer's to see, nil when it is: by the document the engine has committed, which a Back can turn into a
    /// file the pane's saved address never says, and by the address the pane is headed for.
    static func withheld(_ session: ClaudeSession) -> (reason: String, address: String)? {
        if let committed = session.chromiumPage?.committedAddress, refusal(of: committed) == "private" { return ("private", committed) }
        let address = session.record.url ?? ""
        return refusal(of: address).map { ($0, address) }
    }

    /// Ends every view of a page: its pane closed, or what it shows isn't shared, such as a local address, which the viewer then loads through the
    /// port proxy.
    func end(_ page: SharedPage, _ reason: String, at address: String = "") {
        for viewer in page.viewers {
            viewer.channel.send(["t": "gone", "reason": reason, "url": reason == "local" ? address : ""])
            drop(viewer)
        }
    }

    static func isShown(_ address: String) -> Bool {
        let scheme = URL(string: address)?.scheme?.lowercased()
        return (scheme == "http" || scheme == "https") && !PeerPane.isLocalAddress(address)
    }

    private func received(_ channel: SharedPageSocket.Channel, _ line: String) {
        if let early = arriving[ObjectIdentifier(channel)] {
            if early.count < 100 { arriving[ObjectIdentifier(channel)] = early + [line] }
            return
        }
        guard let viewer = channels[ObjectIdentifier(channel)], let page = panes[viewer.pane],
              let message = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { return }
        // Removed or unpaired since the last look: nothing more is taken from it.
        guard viewer.identity.isListed else { return shutOut(viewer) }
        guard !page.shutIfWithheld() else { return }
        page.take(message, from: viewer)
    }

    private func ended(_ channel: SharedPageSocket.Channel) {
        arriving[ObjectIdentifier(channel)] = nil
        guard let viewer = channels.removeValue(forKey: ObjectIdentifier(channel)), let page = panes[viewer.pane] else { return }
        page.remove(viewer)
        if page.viewers.isEmpty { panes[viewer.pane] = nil }
        if panes.isEmpty { rest() }
    }

    /// A viewer that isn't listed is told so: the retry the page server refuses says nothing a browser can read.
    private func refuse(_ channel: SharedPageSocket.Channel) {
        channel.send(["t": "gone", "reason": "unlisted"])
        channel.close()
    }

    private func shutOut(_ viewer: SharedViewer) {
        refuse(viewer.channel)
        ended(viewer.channel)
    }

    private func drop(_ viewer: SharedViewer) {
        viewer.channel.close()
        ended(viewer.channel)
    }

    /// Everything that runs only while someone watches.
    private func begin() {
        guard timer == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "A page is shared with another machine")
        timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { ChromiumPump.shared.afterPump { self?.tick() } }
        }
        RunLoop.main.add(timer!, forMode: .common)
        // What is done at this Mac in a shared page takes its size back.
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .scrollWheel, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.atThisMac(event) }
            return event
        }
        // A page's menu (a `<select>`, a right click) would open on this Mac's screen and hold the engine until someone here closed it.
        menuObserver = NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil) { [weak self] note in
            guard let menu = note.object as? NSMenu else { return }
            MainActor.assumeIsolated { self?.menuOpened(menu) }
        }
    }

    private func rest() {
        timer?.invalidate()
        timer = nil
        if let inputMonitor { NSEvent.removeMonitor(inputMonitor) }
        inputMonitor = nil
        if let menuObserver { NotificationCenter.default.removeObserver(menuObserver) }
        menuObserver = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func tick() {
        for viewer in Array(channels.values) where !viewer.identity.isListed { shutOut(viewer) }
        for (id, page) in panes {
            guard page.viewers.first.flatMap({ hosted(id, for: $0.identity) }) === page.session else {
                end(page, "closed")
                continue
            }
            page.tick()
        }
    }

    private func atThisMac(_ event: NSEvent) {
        guard let window = event.window else { return }
        for page in panes.values {
            guard let view = page.session.chromiumPage, view.window === window else { continue }
            let inside = event.type == .keyDown
                ? (window.firstResponder as? NSView)?.isDescendant(of: view) == true
                : view.bounds.contains(view.convert(event.locationInWindow, from: nil))
            if inside { page.takenBack() }
        }
    }

    private func menuOpened(_ menu: NSMenu) {
        guard menu.supermenu == nil, menu !== NSApp.mainMenu, let page = panes.values.first(where: \.justDriven) else { return }
        // The menu tracks in a loop of its own from here: only a timer in the common modes reaches into it, on the main thread, where it was made.
        nonisolated(unsafe) let opened = menu
        let close = Timer(timeInterval: 0.05, repeats: false) { _ in
            MainActor.assumeIsolated { opened.cancelTracking() }
            MainActor.assumeIsolated { ChromiumPump.shared.afterPump { page.menuClosed() } }
        }
        RunLoop.main.add(close, forMode: .common)
    }
}

/// One connection watching a page.
@MainActor
final class SharedViewer {
    let channel: SharedPageSocket.Channel
    let identity: SharedViewerIdentity
    let pane: UUID
    /// The viewer's pane in points and its screen's scale, once it has said.
    var size: (width: Int, height: Int, scale: Double)?
    /// A frame is on its way and the viewer hasn't said it drew it.
    var drawing: Date?
    /// A newer frame came while it was drawing.
    var behind = false

    init(channel: SharedPageSocket.Channel, identity: SharedViewerIdentity, pane: UUID) {
        self.channel = channel
        self.identity = identity
        self.pane = pane
    }
}

/// One pane's page while it is watched: a DevTools session of Varnick's own on it, the frames it gives, and what the viewers send.
@MainActor
final class SharedPage {
    let session: ClaudeSession
    private(set) var viewers: [SharedViewer] = []

    private struct Frame {
        var data: String
        var width: Int
        var height: Int
    }

    private var devtools: (target: String, session: String)?
    private var attaching = false
    private var frame: Frame?
    /// The last picture of the screencast as it came, so the same one again (a still's doing) is not sent on.
    private var cast = ""
    /// The screencast's frame not yet acknowledged, while no viewer can take another.
    private var owedAck: Int?
    private var still: DispatchWorkItem?
    /// The viewer whose size the page is laid out at: the last one to do something in it.
    private weak var owner: SharedViewer?
    private var applied: (width: Int, height: Int, scale: Double)?
    /// How often in a row the override was set again for a picture of another shape.
    private var relaid = 0
    /// The changes of the picture's size, the owner's (`layouts`) and the pane's: as they stood at the last look, and when the page was last pictured.
    private var layouts = 0
    private var sizeSeen: [Double] = [], sizePictured: [Double] = []
    private var drivenAt = Date.distantPast
    private var takenBackAt = Date.distantPast
    private var state: [String: Any] = [:]
    private var history: (back: Bool, forward: Bool, address: String, title: String) = (false, false, "", "")
    private var fields: [[Double]] = []
    private var asking = false
    private var sentDialog: UInt64?
    /// The `<select>` the viewer is choosing in, as the engine's handle to it.
    private var select: String?
    private var chooser: Int?
    /// Counts the choosers: what a viewer sends names the one it answers, and what was on its way to an earlier one is dropped.
    private var chooserCount = 0
    /// The viewer the chooser went to: the one whose files it takes.
    private weak var uploader: SharedViewer?
    private var upload: Upload?
    /// The mouse buttons the viewer holds, as DevTools counts them.
    private var buttons = 0

    private struct Upload {
        var folder: URL
        var files: [URL] = []
        var writing: FileHandle?
        var bytes = 0
    }

    private static let mostUploadBytes = 200_000_000, mostUploadFiles = 20
    /// The most a picture may be, as base64 (a little over 1 MB of JPEG): what a slow link still takes within the ten seconds a viewer waits to
    /// hear anything, and far under what the page server's socket holds.
    private static let mostPicture = 1_400_000
    /// The screencast's quality and longest side, stepped down while a page's picture is over `mostPicture`.
    private static let casts = [(quality: 80, side: 4096), (quality: 45, side: 4096), (quality: 25, side: 2048), (quality: 25, side: 1280), (quality: 20, side: 800)]
    private var step = 0

    private func startCast() {
        command("Page.startScreencast", ["format": "jpeg", "quality": Self.casts[step].quality, "maxWidth": Self.casts[step].side, "maxHeight": Self.casts[step].side])
        shootSoon()
    }

    /// The screencast owes no picture until the page changes, so a page at rest would leave a viewer with none: taken here when none has come.
    private func shootSoon() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.viewers.isEmpty, self.frame == nil else { return }
            self.command("Page.getLayoutMetrics") { [weak self] result in
                guard let self, let viewport = result?["cssVisualViewport"] as? [String: Any], let width = (viewport["clientWidth"] as? NSNumber)?.intValue,
                      let height = (viewport["clientHeight"] as? NSNumber)?.intValue else { return }
                let size = self.applied.map { (width: $0.width, height: $0.height) } ?? (width: width, height: height)
                let asked = self.step
                self.command("Page.captureScreenshot", ["format": "jpeg", "quality": Self.casts[asked].quality, "optimizeForSpeed": true]) { [weak self] result in
                    guard let self, !self.shutIfWithheld(), self.frame == nil, self.step == asked, let data = result?["data"] as? String else { return }
                    if data.utf8.count > Self.mostPicture {
                        guard self.step < Self.casts.count - 1 else { return }
                        self.step += 1
                        self.command("Page.stopScreencast")
                        return self.startCast()
                    }
                    let shot = Frame(data: data, width: size.width, height: size.height)
                    self.frame = shot
                    for viewer in self.viewers { self.deliver(shot, to: viewer) }
                }
            }
        }
    }

    init(session: ClaudeSession) {
        self.session = session
    }

    var isDriven: Bool { !viewers.isEmpty && drivenAt > takenBackAt && Date().timeIntervalSince(drivenAt) < 30 }
    /// Something was just sent to the page by a viewer, and nothing done at this Mac since: a menu opening now is the viewer's.
    var justDriven: Bool { drivenAt > takenBackAt && Date().timeIntervalSince(drivenAt) < 1.5 }

    func add(_ viewer: SharedViewer) {
        viewers.append(viewer)
        // Made and loaded as showing it would, when this Mac never has.
        if !session.started { session.start() }
        session.chromiumPage?.isShared = true
        if let frame, SharedPages.withheld(session) == nil { deliver(frame, to: viewer) }
        if !state.isEmpty { viewer.channel.send(state) }
        sentDialog = nil
        tick()
    }

    func remove(_ viewer: SharedViewer) {
        viewers.removeAll { $0 === viewer }
        if owner === viewer { owner = nil }
        // What it had sent in part would be attached with the next one's.
        if uploader === viewer {
            abandonUpload()
            chooser = nil
        }
        guard viewers.isEmpty else {
            if owner == nil { owner = viewers.last { $0.size != nil } }
            return layOut()
        }
        detach()
        session.chromiumPage?.isShared = false
    }

    private func detach() {
        still?.cancel()
        abandonUpload()
        if let devtools {
            EnginePipe.shared.forget(session: devtools.session)
            // Which ends the screencast and the size set with it.
            EnginePipe.shared.send("Target.detachFromTarget", ["sessionId": devtools.session])
        }
        devtools = nil
        applied = nil
        frame = nil
        cast = ""
        sizeSeen = []
        sizePictured = []
        owedAck = nil
        select = nil
        chooser = nil
    }

    private func tellAll(_ message: [String: Any]) {
        for viewer in viewers { viewer.channel.send(message) }
    }

    /// Ends every view when what the pane shows now isn't shared; true when it did. Asked before every picture and every message, both ways.
    @discardableResult
    func shutIfWithheld() -> Bool {
        guard let withheld = SharedPages.withheld(session) else { return false }
        SharedPages.shared.end(self, withheld.reason, at: withheld.address)
        return true
    }

    /// Attaches to the page there is now, and tells the viewers what changed.
    func tick() {
        guard !shutIfWithheld() else { return }
        guard let page = session.chromiumPage else { return report(unavailable: "There is no page for this pane.") }
        page.isShared = true
        guard let target = page.targetID, page.isOpen else { return report(unavailable: page.problem ?? "The page isn't open yet.") }
        if devtools?.target != target { return attach(to: target) }
        for viewer in viewers where viewer.drawing.map({ Date().timeIntervalSince($0) > 2 }) == true {
            viewer.drawing = nil
            drew(viewer)
        }
        followSize(page)
        sendDialog(page)
        sendState(page)
    }

    /// After a still the screencast can miss a change of size, a viewer's or the pane's, and leave viewers a picture of the old one, which their
    /// taps then miss by. So a size that has changed and then held for a look is pictured afresh.
    private func followSize(_ page: ChromiumPage) {
        // The size too: a parked view is resized by the move to and from its window, which is no change of the pane's.
        let size = [Double(layouts), Double(page.resizes), page.viewSize.width, page.viewSize.height]
        defer { sizeSeen = size }
        if sizePictured.isEmpty { sizePictured = size }
        guard size == sizeSeen, size != sizePictured else { return }
        sizePictured = size
        cast = ""
        frame = nil
        if let applied { override(applied) }
        command("Page.stopScreencast")
        startCast()
    }

    private func report(unavailable reason: String) {
        if devtools != nil { detach() }
        guard state["unavailable"] as? String != reason else { return }
        state = ["t": "unavailable", "unavailable": reason]
        tellAll(state)
    }

    private func attach(to target: String) {
        guard !attaching else { return }
        detach()
        attaching = true
        EnginePipe.shared.send("Target.attachToTarget", ["targetId": target, "flatten": true]) { [weak self] result in
            guard let self else { return }
            self.attaching = false
            guard let id = result?["sessionId"] as? String else { return }
            guard !self.viewers.isEmpty else { return EnginePipe.shared.send("Target.detachFromTarget", ["sessionId": id]) }
            self.devtools = (target, id)
            self.state = [:]
            EnginePipe.shared.listen(to: id) { [weak self] method, params in self?.event(method, params) }
            self.step = 0
            self.startCast()
            if self.owner == nil { self.owner = self.viewers.last { $0.size != nil } }
            self.layOut()
            if self.owner != nil { self.intercept(true) }
        }
    }

    private func command(_ method: String, _ params: [String: Any] = [:], done: (@MainActor ([String: Any]?) -> Void)? = nil) {
        guard let devtools else { return }
        EnginePipe.shared.send(method, params, session: devtools.session, done: done)
    }

    private func evaluate(_ script: String, _ done: @escaping @MainActor (Any?) -> Void) {
        command("Runtime.evaluate", ["expression": script, "returnByValue": true]) { result in
            done((result?["result"] as? [String: Any])?["value"])
        }
    }

    // MARK: Frames

    private func event(_ method: String, _ params: [String: Any]) {
        switch method {
        case "Page.screencastFrame":
            guard let data = params["data"] as? String, let ack = params["sessionId"] as? Int, let about = params["metadata"] as? [String: Any],
                  let width = (about["deviceWidth"] as? NSNumber)?.intValue, let height = (about["deviceHeight"] as? NSNumber)?.intValue else { return }
            // The page can turn to one that isn't shared between two looks: no picture of it is sent.
            guard !shutIfWithheld() else { return }
            // A host pane that is resized (a popup opens beside it) takes its own size back under the override: the picture then has the pane's shape,
            // the page in a corner of it. The override is set again and that picture isn't sent; a shape that stays is sent as it is.
            if let applied {
                if Self.shaped(width, height, like: applied) {
                    relaid = 0
                } else if relaid < 3 {
                    relaid += 1
                    override(applied)
                    return command("Page.screencastFrameAck", ["sessionId": ack])
                }
            }
            guard data != cast else { return command("Page.screencastFrameAck", ["sessionId": ack]) }
            // Too much to send: the screencast starts again a step smaller, which ends what was still to be acknowledged of this one.
            if data.utf8.count > Self.mostPicture, step < Self.casts.count - 1 {
                step += 1
                frame = nil
                command("Page.stopScreencast")
                return startCast()
            }
            cast = data
            let size = points(width, height)
            let next = Frame(data: data, width: size.width, height: size.height)
            frame = next
            var taken = false
            for viewer in viewers where deliver(next, to: viewer) { taken = true }
            if taken { command("Page.screencastFrameAck", ["sessionId": ack]) } else { owedAck = ack }
            sharpenSoon()
        case "Page.fileChooserOpened":
            guard !shutIfWithheld(), let node = params["backendNodeId"] as? Int, let owner else { return }
            abandonUpload()
            chooser = node
            uploader = owner
            chooserCount += 1
            owner.channel.send(["t": "chooser", "ask": chooserCount, "multiple": params["mode"] as? String == "selectMultiple"])
        default:
            break
        }
    }

    /// The page's size in its own points, which input is given in. Under an emulated scale that isn't this screen's the engine reports the picture's size
    /// times the ratio of the two, so a picture of the emulated shape is taken at the emulated size.
    private func points(_ width: Int, _ height: Int) -> (width: Int, height: Int) {
        guard let applied, Self.shaped(width, height, like: applied) else { return (width, height) }
        return (applied.width, applied.height)
    }

    private static func shaped(_ width: Int, _ height: Int, like size: (width: Int, height: Int, scale: Double)) -> Bool {
        abs(width * size.height - height * size.width) <= 2 * max(width, height)
    }

    /// Sends a frame unless the viewer is still drawing the last one, which then gets the newest once it has.
    @discardableResult
    private func deliver(_ frame: Frame, to viewer: SharedViewer) -> Bool {
        guard viewer.drawing == nil else {
            viewer.behind = true
            return false
        }
        viewer.drawing = Date()
        viewer.behind = false
        viewer.channel.send(["t": "frame", "w": frame.width, "h": frame.height, "d": frame.data])
        return true
    }

    private func drew(_ viewer: SharedViewer) {
        viewer.drawing = nil
        if viewer.behind, let frame { deliver(frame, to: viewer) }
        if let owedAck {
            self.owedAck = nil
            command("Page.screencastFrameAck", ["sessionId": owedAck])
        }
    }

    /// The screencast's pictures are a point a pixel. Once the page is still, one is taken at the screen's own scale when some viewer's is sharp.
    /// Every viewer is sent it: a change made as it is taken can be in it and in no picture of the screencast's.
    private func sharpenSoon() {
        still?.cancel()
        guard viewers.contains(where: { ($0.size?.scale ?? 1) > 1 }) else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, let shown = self.frame else { return }
            let before = self.cast
            self.command("Page.captureScreenshot", ["format": "jpeg", "quality": 85, "optimizeForSpeed": true]) { [weak self] result in
                guard let self, !self.shutIfWithheld(), self.cast == before, let data = result?["data"] as? String,
                      data.utf8.count <= Self.mostPicture else { return }
                let sharp = Frame(data: data, width: shown.width, height: shown.height)
                self.frame = sharp
                for viewer in self.viewers { self.deliver(sharp, to: viewer) }
            }
        }
        still = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
    }

    // MARK: Size

    /// Lays the page out at the owner's size, or at its own pane's with no owner.
    private func layOut() {
        guard devtools != nil else { return }
        guard let size = owner?.size else {
            if applied != nil {
                command("Emulation.clearDeviceMetricsOverride")
                layouts += 1
            }
            applied = nil
            return
        }
        guard applied.map({ $0 != size }) ?? true else { return }
        applied = size
        layouts += 1
        relaid = 0
        override(size)
    }

    private func override(_ size: (width: Int, height: Int, scale: Double)) {
        command("Emulation.setDeviceMetricsOverride", ["width": size.width, "height": size.height, "deviceScaleFactor": size.scale, "mobile": false])
    }

    /// The viewer did something in the page: its size is the page's, and a file the page asks for is its to choose. For a click or a scroll
    /// (`later`) the size waits until the engine has had it (`sizeAfter`): its place is in the picture the viewer saw, which a new size lays out again.
    private func drives(_ viewer: SharedViewer, later: Bool = false) {
        drivenAt = Date()
        if owner !== viewer {
            owner = viewer
            if !later { layOut() }
            intercept(true)
        }
    }

    /// The engine's answer to a click or a scroll: the page takes its driver's size, if it hasn't.
    private var sizeAfter: @MainActor ([String: Any]?) -> Void {
        { [weak self] _ in self?.layOut() }
    }

    /// Whether a file the page asks for is chosen by the viewer, in place of this Mac's own dialog.
    private func intercept(_ on: Bool) {
        if on { command("Page.enable") }
        command("Page.setInterceptFileChooserDialog", ["enabled": on])
    }

    /// Something was done at this Mac in the page: the page is its own size again, and its file dialogs open here.
    func takenBack() {
        takenBackAt = Date()
        guard owner != nil else { return }
        owner = nil
        layOut()
        intercept(false)
    }

    // MARK: What viewers send

    func take(_ message: [String: Any], from viewer: SharedViewer) {
        func number(_ key: String, _ range: ClosedRange<Double>) -> Double {
            let value = (message[key] as? NSNumber)?.doubleValue ?? 0
            return value.isFinite ? min(max(value, range.lowerBound), range.upperBound) : 0
        }
        func text(_ key: String, _ most: Int) -> String { String((message[key] as? String ?? "").prefix(most)) }
        let x = number("x", 0...10_000), y = number("y", 0...10_000), modifiers = Int(number("mods", 0...15))
        switch message["t"] as? String {
        case "size":
            let size = (width: Int(number("w", 100...2600)), height: Int(number("h", 100...2000)), scale: number("dpr", 1...2))
            let first = viewer.size == nil
            viewer.size = size
            if owner === viewer { layOut() } else if owner == nil && first { drives(viewer) }
        case "ack":
            drew(viewer)
        case "mouse":
            let kind = ["down": "mousePressed", "up": "mouseReleased", "move": "mouseMoved"][text("kind", 4)]
            let button = ["left", "middle", "right"].contains(text("button", 6)) ? text("button", 6) : "none"
            guard let kind else { return }
            if kind == "mousePressed" { drives(viewer, later: true) } else if owner === viewer { drivenAt = kind == "mouseReleased" ? Date() : drivenAt }
            buttons = Int(number("buttons", 0...7))
            command("Input.dispatchMouseEvent", ["type": kind, "x": x, "y": y, "button": button, "buttons": buttons,
                                                 "clickCount": Int(number("clicks", 0...3)), "modifiers": modifiers],
                    done: kind == "mouseReleased" ? sizeAfter : nil)
        case "wheel":
            drives(viewer, later: true)
            command("Input.dispatchMouseEvent", ["type": "mouseWheel", "x": x, "y": y, "deltaX": number("dx", -5000...5000),
                                                 "deltaY": number("dy", -5000...5000), "buttons": buttons, "modifiers": modifiers], done: sizeAfter)
        case "key":
            drives(viewer)
            key(text("key", 32), code: text("code", 32), keyCode: Int(number("keyCode", 0...255)), text: text("text", 8), modifiers: modifiers,
                down: text("kind", 4) == "down")
        case "text":
            drives(viewer)
            let typed = text("text", 100_000)
            if !typed.isEmpty { command("Input.insertText", ["text": typed]) }
        case "copy":
            copy(for: viewer, cut: message["cut"] as? Bool == true)
        case "navigate":
            // As the address typed into this pane's own bar, which also takes a local one; anything but http and https is refused.
            let typed = text("url", 8000)
            guard ClaudeSession.httpURL(from: typed) != nil else { return viewer.channel.send(["t": "note", "text": "Only http and https addresses can be opened."]) }
            drives(viewer)
            session.load(typed)
        case "back", "forward":
            drives(viewer)
            travel(back: message["t"] as? String == "back")
        case "reload":
            drives(viewer)
            session.reload()
        case "dialog":
            guard let page = session.chromiumPage, let dialog = page.openDialog, String(dialog.id) == text("id", 24) else { return }
            page.answerDialog(dialog.id, message["accept"] as? Bool == true, text("text", 100_000))
        case "select":
            choose(Int(number("index", -1...100_000)))
        case "file":
            guard viewer === uploader, number("ask", 0...1e9) == Double(chooserCount) else { break }
            receive(text("name", 300), data: message["data"] as? String ?? "", starts: message["start"] as? Bool == true)
        case "files":
            guard viewer === uploader, number("ask", 0...1e9) == Double(chooserCount) else { break }
            finishUpload(cancelled: message["cancel"] as? Bool == true, from: viewer)
        default:
            break
        }
    }

    /// Back or forward, only to a web page: the history may hold a file or one of the engine's own pages, which aren't shared.
    private func travel(back: Bool) {
        command("Page.getNavigationHistory") { [weak self] result in
            guard let self, let index = result?["currentIndex"] as? Int, let entries = result?["entries"] as? [[String: Any]] else { return }
            let next = index + (back ? -1 : 1)
            guard entries.indices.contains(next), ClaudeSession.httpURL(from: entries[next]["url"] as? String ?? "") != nil else { return }
            self.session.chromiumPage?.travel(back: back)
        }
    }

    /// The Mac editing commands of the keys that have no character: a key sent over DevTools runs none by itself.
    private static func editingCommands(_ key: String, _ modifiers: Int) -> [String] {
        let alt = modifiers & 1 != 0, control = modifiers & 2 != 0, meta = modifiers & 4 != 0, shift = modifiers & 8 != 0
        guard !control else { return [] }
        let selecting = shift ? "AndModifySelection" : ""
        if meta {
            switch key {
            case "a", "A": return ["selectAll"]
            case "z", "Z": return [shift ? "redo" : "undo"]
            case "ArrowLeft": return ["moveToLeftEndOfLine" + selecting]
            case "ArrowRight": return ["moveToRightEndOfLine" + selecting]
            case "ArrowUp": return ["moveToBeginningOfDocument" + selecting]
            case "ArrowDown": return ["moveToEndOfDocument" + selecting]
            case "Backspace": return ["deleteToBeginningOfLine"]
            default: return []
            }
        }
        if alt {
            switch key {
            case "ArrowLeft": return ["moveWordLeft" + selecting]
            case "ArrowRight": return ["moveWordRight" + selecting]
            case "Backspace": return ["deleteWordBackward"]
            case "Delete": return ["deleteWordForward"]
            default: return []
            }
        }
        return []
    }

    private func key(_ key: String, code: String, keyCode: Int, text: String, modifiers: Int, down: Bool) {
        var event: [String: Any] = ["key": key, "code": code, "windowsVirtualKeyCode": keyCode, "modifiers": modifiers]
        guard down else {
            event["type"] = "keyUp"
            return command("Input.dispatchKeyEvent", event)
        }
        let commands = Self.editingCommands(key, modifiers)
        let typed = modifiers & 6 != 0 ? "" : key == "Enter" ? "\r" : text
        event["type"] = typed.isEmpty ? "rawKeyDown" : "keyDown"
        if !typed.isEmpty {
            event["text"] = typed
            event["unmodifiedText"] = typed
        }
        if !commands.isEmpty { event["commands"] = commands }
        command("Input.dispatchKeyEvent", event)
    }

    /// The element with the keyboard, through shadow roots and same-origin frames.
    private static let focused = """
        let d = document, e = d.activeElement;
        for (;;) {
          if (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;
          else if (e && e.tagName === 'IFRAME' && e.contentDocument) { d = e.contentDocument; e = d.activeElement; }
          else break;
        }
        """

    /// What is selected in the page, to the viewer that asked and no other. A password field gives nothing.
    private func copy(for viewer: SharedViewer, cut: Bool) {
        // A frame of another site can't be read from the page: it says so, in place of copying nothing.
        let script = "(() => { \(Self.focused) if (e && (e.tagName === 'IFRAME' || e.tagName === 'FRAME')) return { frame: true };"
            + " if (e && (e.tagName === 'INPUT' || e.tagName === 'TEXTAREA')) {"
            + " if (e.type === 'password') return ''; try { return e.value.substring(e.selectionStart, e.selectionEnd) } catch { return '' } }"
            + " return String(d.getSelection()) })()"
        evaluate(script) { [weak self] value in
            guard let self, !self.shutIfWithheld() else { return }
            if (value as? [String: Any])?["frame"] != nil {
                viewer.channel.send(["t": "note", "text": "This part of the page is a frame from another site: copy from it at the host."])
            }
            let text = String((value as? String ?? "").prefix(1_000_000))
            viewer.channel.send(["t": "clipboard", "text": text])
            if cut, !text.isEmpty {
                self.key("Backspace", code: "Backspace", keyCode: 8, text: "", modifiers: 0, down: true)
                self.key("Backspace", code: "Backspace", keyCode: 8, text: "", modifiers: 0, down: false)
            }
        }
    }

    /// A menu the viewer's input opened has been closed here. A `<select>`'s choices go to the viewer to pick from.
    func menuClosed() {
        let found = "(() => { \(Self.focused) return e && e.tagName === 'SELECT' ? e : e && (e.tagName === 'IFRAME' || e.tagName === 'FRAME') ? 'frame' : null })()"
        command("Runtime.evaluate", ["expression": found]) { [weak self] result in
            guard let self, !self.shutIfWithheld(), let element = result?["result"] as? [String: Any] else { return }
            if element["value"] as? String == "frame" {
                self.owner?.channel.send(["t": "note", "text": "A menu inside a frame from another site can only be used at the host."])
                return
            }
            guard let handle = element["objectId"] as? String else { return }
            self.select = handle
            let list = "function () { return { selected: this.selectedIndex, options: Array.from(this.options).slice(0, 2000).map(o => ({"
                + " label: o.label.slice(0, 300), group: o.parentElement.tagName === 'OPTGROUP' ? o.parentElement.label.slice(0, 300) : '',"
                + " disabled: o.disabled || (o.parentElement.tagName === 'OPTGROUP' && o.parentElement.disabled) })) } }"
            self.command("Runtime.callFunctionOn", ["objectId": handle, "functionDeclaration": list, "returnByValue": true]) { [weak self] result in
                guard let self, !self.shutIfWithheld(), var choices = (result?["result"] as? [String: Any])?["value"] as? [String: Any] else { return }
                choices["t"] = "select"
                self.owner?.channel.send(choices)
            }
        }
    }

    private func choose(_ index: Int) {
        guard let select, index >= 0 else { return }
        self.select = nil
        drivenAt = Date()
        let pick = "function (i) { const o = this.options[i]; if (!o || o.disabled || this.selectedIndex === i) return; this.selectedIndex = i;"
            + " this.dispatchEvent(new Event('input', { bubbles: true })); this.dispatchEvent(new Event('change', { bubbles: true })) }"
        command("Runtime.callFunctionOn", ["objectId": select, "functionDeclaration": pick, "arguments": [["value": index]]])
    }

    // MARK: Files

    /// A piece of a file the viewer chose for the page's file field, written into a folder of this upload's own.
    private func receive(_ name: String, data: String, starts: Bool) {
        guard chooser != nil, let piece = Data(base64Encoded: data) else { return }
        if upload == nil {
            upload = Upload(folder: SharedPages.uploadsFolder.appendingPathComponent(UUID().uuidString, isDirectory: true))
        }
        guard var upload else { return }
        upload.bytes += piece.count
        guard upload.bytes <= Self.mostUploadBytes else { return abandonUpload() }
        if starts {
            try? upload.writing?.close()
            upload.writing = nil
            guard upload.files.count < Self.mostUploadFiles else { return abandonUpload() }
            // The name alone, never a path: each file in a folder of its own, so two of one name stay two.
            var safe = (name as NSString).lastPathComponent.filter { $0 != "/" && !$0.isNewline && $0 != "\0" }
            while safe.hasPrefix(".") { safe.removeFirst() }
            while safe.utf8.count > 200 { safe.removeFirst() }
            let folder = upload.folder.appendingPathComponent(String(upload.files.count), isDirectory: true)
            let file = folder.appendingPathComponent(safe.isEmpty ? "file" : safe)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]),
                  let handle = try? FileHandle(forWritingTo: file) else { return abandonUpload() }
            upload.files.append(file)
            upload.writing = handle
        }
        try? upload.writing?.write(contentsOf: piece)
        self.upload = upload
    }

    private func finishUpload(cancelled: Bool, from viewer: SharedViewer) {
        guard let node = chooser else { return }
        chooser = nil
        guard !cancelled, let done = upload, !done.files.isEmpty, let holder = session.chromiumPage else { return abandonUpload() }
        try? done.writing?.close()
        upload = nil
        holder.uploads.append(done.folder)
        drivenAt = Date()
        command("DOM.setFileInputFiles", ["files": done.files.map(\.path), "backendNodeId": node]) { result in
            if result == nil { viewer.channel.send(["t": "note", "text": "The page didn't take the file."]) }
        }
    }

    private func abandonUpload() {
        guard let upload else { return }
        try? upload.writing?.close()
        try? FileManager.default.removeItem(at: upload.folder)
        self.upload = nil
    }

    // MARK: What the viewers are told

    private func sendDialog(_ page: ChromiumPage) {
        let dialog = page.openDialog
        guard dialog?.id != sentDialog else { return }
        sentDialog = dialog?.id
        guard let dialog else { return tellAll(["t": "dialog"]) }
        tellAll(["t": "dialog", "id": String(dialog.id), "kind": dialog.kind.rawValue, "title": dialog.title, "message": String(dialog.message.prefix(10_000)),
                 "value": String(dialog.defaultText.prefix(10_000))])
    }

    private func sendState(_ page: ChromiumPage) {
        let address = session.record.url ?? ""
        // The history's title for the address showing: a Back within the engine's cache tells the page no title again.
        let title = history.address == address && !history.title.isEmpty ? history.title : page.title
        let next: [String: Any] = ["t": "state", "url": address, "title": title, "back": history.back, "forward": history.forward, "fields": fields]
        // Another page is tried at full quality again.
        if step > 0, let last = state["url"] as? String, last != address {
            step = 0
            frame = nil
            command("Page.stopScreencast")
            startCast()
        }
        if !NSDictionary(dictionary: next).isEqual(to: state) {
            state = next
            tellAll(next)
        }
        // A page on a dialog runs nothing, and a question to it would wait.
        guard !asking, page.openDialog == nil else { return }
        asking = true
        command("Page.getNavigationHistory") { [weak self] result in
            guard let self else { return }
            self.asking = false
            guard let index = result?["currentIndex"] as? Int, let entries = result?["entries"] as? [[String: Any]], entries.indices.contains(index) else { return }
            self.history = (index > 0, index < entries.count - 1, entries[index]["url"] as? String ?? "", entries[index]["title"] as? String ?? "")
        }
        // A phone raises its keyboard only as a finger lifts, so it is told where the page's fields are before one does.
        guard viewers.contains(where: { if case .device = $0.identity { true } else { false } }) else { return }
        let script = "(() => { const out = []; for (const e of document.querySelectorAll('input:not([type=button]):not([type=submit]):not([type=checkbox]):not([type=radio]):not([type=file]):not([type=range]):not([type=color]), textarea, [contenteditable=\"\"], [contenteditable=true]')) {"
            + " const r = e.getBoundingClientRect(); if (r.width > 0 && r.height > 0 && r.bottom > 0 && r.top < innerHeight && out.length < 200) out.push([r.left, r.top, r.width, r.height].map(Math.round)) } return out })()"
        evaluate(script) { [weak self] value in
            self?.fields = (value as? [[NSNumber]])?.map { $0.map(\.doubleValue) } ?? []
        }
    }
}
