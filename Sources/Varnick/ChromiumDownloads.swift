import AppKit
import VarnickPeer

/// Says the downloads of a page pane that the engine's hook is never asked about. A session driving the page over CDP (Playwright, Puppeteer, a devtools
/// server) may set `Browser.setDownloadBehavior`, whose scope goes ahead of the page's hook (zebkit's hooks.h): the file is saved where that client chose,
/// and the pane said nothing. While CDP is served, this is a client of its own with behavior "default", which leaves the hook in charge when nothing
/// overrides it and still hears every download's events (measured 2026-12-13: with another client set to "allow" both are told, and with none the hook
/// saves into Downloads as before). The notes it adds are for the downloads the hook never claimed (`PageDownloadLedger`, `make check-download`).
///
/// Everything here is the main thread's. Nothing runs inside a pump: the socket's callbacks are queued to the main queue like the hook's own work.
@MainActor
enum DownloadWatch {
    private static var task: URLSessionWebSocketTask?
    private static var port: UInt32?
    private static var ledger = PageDownloadLedger()
    private static var connecting = false
    private static var settleQueued = false
    private static var nextCommand = 1

    /// Keeps a connection to the endpoint on `port` (the browser's own, not a page's), made once and again after it drops while CDP is still served.
    static func ensure(port: UInt32) {
        if self.port != port { stop() }
        self.port = port
        guard task == nil, !connecting else { return }
        connecting = true
        let version = URL(string: "http://127.0.0.1:\(port)/json/version")!
        URLSession.shared.dataTask(with: version) { data, _, _ in
            let address = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }.flatMap { $0["webSocketDebuggerUrl"] as? String }
            DispatchQueue.main.async { MainActor.assumeIsolated { connect(address, on: port) } }
        }.resume()
    }

    /// CDP stopped: the socket is closed by that, and what was waiting for a note is dropped.
    static func stop() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
        port = nil
        connecting = false
        ledger = PageDownloadLedger()
    }

    /// The hook was asked about a download of `url`: its note is the pane's.
    static func hookSaw(url: String) {
        ledger.hookSaw(url: url, now: Date())
    }

    private static func connect(_ address: String?, on served: UInt32) {
        connecting = false
        guard port == served else { return }
        guard let address, let url = URL(string: address) else { return retry(served, "no browser address from CDP") }
        let socket = URLSession.shared.webSocketTask(with: url)
        task = socket
        socket.resume()
        // "default" keeps the page's hook as it is; events are what this is for.
        send(["method": "Browser.setDownloadBehavior", "params": ["behavior": "default", "eventsEnabled": true]], on: socket)
        listen(on: socket, served: served)
    }

    private static func listen(on socket: URLSessionWebSocketTask, served: UInt32) {
        socket.receive { result in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard task === socket else { return }
                    switch result {
                    case .success(let message):
                        if case .string(let text) = message { heard(text) }
                        listen(on: socket, served: served)
                    case .failure(let error):
                        task = nil
                        retry(served, error.localizedDescription)
                    }
                }
            }
        }
    }

    /// CDP still served but the socket gone (the endpoint restarted, or a connection failed): tried again in 2 s, for as long as it is served.
    private static func retry(_ served: UInt32, _ reason: String) {
        guard port == served else { return }
        NSLog("Varnick: the download watch on CDP port \(served) isn't connected: \(reason)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            MainActor.assumeIsolated { if port == served { ensure(port: served) } }
        }
    }

    private static func send(_ command: [String: Any], on socket: URLSessionWebSocketTask) {
        var command = command
        command["id"] = nextCommand
        nextCommand += 1
        guard let data = try? JSONSerialization.data(withJSONObject: command), let text = String(data: data, encoding: .utf8) else { return }
        socket.send(.string(text)) { _ in }
    }

    private static func heard(_ text: String) {
        guard let event = PageDownloadEvents.parse(text) else { return }
        tell(ledger.feed(event, now: Date()))
        settleLater()
    }

    /// A begun download is decided once the hook has had its moment to claim it.
    private static func settleLater() {
        guard ledger.hasWaiting, !settleQueued else { return }
        settleQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + PageDownloadLedger.grace + 0.05) {
            MainActor.assumeIsolated {
                settleQueued = false
                tell(ledger.settle(now: Date()))
                settleLater()
            }
        }
    }

    private static func tell(_ notes: [PageDownloadEvents.Note]) {
        for note in notes {
            guard let page = page(for: note.frame) else { continue }
            let guid = note.guid
            page.showWatched(note) { cancel(guid) }
        }
    }

    /// The pane of the page whose main frame the download is of, which is its CDP target. A frame inside a page names the frame and not the target: the
    /// only page there is takes it, and with several it is nobody's (nothing says which of them the frame is in).
    private static func page(for frame: String) -> ChromiumPage? {
        let pages = ChromiumPage.live.allObjects
        if let match = pages.first(where: { $0.targetID == frame }) { return match }
        return pages.count == 1 ? pages.first : nil
    }

    private static func cancel(_ guid: String) {
        guard let task else { return }
        send(["method": "Browser.cancelDownload", "params": ["guid": guid]], on: task)
    }
}
