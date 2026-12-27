import Foundation

/// Varnick's own line to the engine's DevTools, for shared pages (ADR 0064): a pair of pipes inside this one process, which the engine reads and writes as
/// its descriptors 3 and 4 (`--remote-debugging-pipe`). Nothing listens, so no other process can reach it, and both ends are close-on-exec, so no shell or
/// session a pane starts inherits it. Unlike the served CDP endpoint (`ChromiumEngine.serveCDP`) it has no address to give out.
///
/// The messages are Varnick's alone: nothing a viewer sends is passed through (`SharedPage`).
final class EnginePipe: @unchecked Sendable {
    static let shared = EnginePipe()

    /// The descriptors the engine reads and writes, which Chromium fixes.
    private static let engineReads: Int32 = 3, engineWrites: Int32 = 4

    /// Our ends, nil when the descriptors couldn't be taken: pages then can't be shared, and everything else goes on.
    private var ours: (read: Int32, write: Int32)?
    private let writer = DispatchQueue(label: "varnick.engine-pipe")
    private let lock = NSLock()
    private var lastID = 0
    private var replies: [Int: @MainActor (_ result: [String: Any]?) -> Void] = [:]
    /// What takes a session's events, by the session's id.
    private var listeners: [String: @MainActor (_ method: String, _ params: [String: Any]) -> Void] = [:]

    var isAvailable: Bool { ours != nil }

    /// Takes descriptors 3 and 4 for the engine. Called first thing at launch, before anything of this process opens a file: one already open then was
    /// left by whoever started Varnick and nothing here reads it, so it gives way; one that is close-on-exec was opened by this process and is kept.
    func reserve() {
        for number in [Self.engineReads, Self.engineWrites] {
            let flags = fcntl(number, F_GETFD)
            if flags >= 0, flags & FD_CLOEXEC != 0 { return }
        }
        var toEngine: [Int32] = [0, 0], fromEngine: [Int32] = [0, 0]
        guard pipe(&toEngine) == 0 else { return }
        guard pipe(&fromEngine) == 0 else { return toEngine.forEach { close($0) } }
        // Out of the way first, since the pipes themselves may have been given 3 and 4.
        let moved = (toEngine + fromEngine).map { fcntl($0, F_DUPFD_CLOEXEC, 100) }
        (toEngine + fromEngine).forEach { close($0) }
        guard moved.allSatisfy({ $0 >= 0 }), dup2(moved[0], Self.engineReads) >= 0, dup2(moved[3], Self.engineWrites) >= 0 else {
            return moved.forEach { close($0) }
        }
        close(moved[0])
        close(moved[3])
        _ = fcntl(Self.engineReads, F_SETFD, FD_CLOEXEC)
        _ = fcntl(Self.engineWrites, F_SETFD, FD_CLOEXEC)
        // A write after the engine has gone is an error to read, not a signal that ends Varnick.
        _ = fcntl(moved[1], F_SETNOSIGPIPE, 1)
        ours = (read: moved[2], write: moved[1])
    }

    /// The switches the engine starts with for the pipe. The second keeps `navigator.webdriver` false, which the first would otherwise turn true, and
    /// sites refuse a sign-in to a browser that says it is driven.
    var engineSwitches: [String] {
        isAvailable ? ["--remote-debugging-pipe", "--disable-blink-features=AutomationControlled"] : []
    }

    /// Reads what the engine says, on a thread of its own. Once, when the engine has started.
    func startReading() {
        guard let ours else { return }
        Thread.detachNewThread { [weak self] in
            var buffer = [UInt8](repeating: 0, count: 1 << 16)
            var pending = Data()
            while true {
                let count = read(ours.read, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0, let self else { return }
                var start = 0
                // Messages end with a zero byte. Only what just came is searched: a frame is hundreds of kilobytes over many reads.
                for index in 0..<count where buffer[index] == 0 {
                    pending.append(contentsOf: buffer[start..<index])
                    self.take(pending)
                    pending.removeAll(keepingCapacity: true)
                    start = index + 1
                }
                pending.append(contentsOf: buffer[start..<count])
            }
        }
    }

    private func take(_ message: Data) {
        guard let object = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any] else { return }
        let id = object["id"] as? Int, session = object["sessionId"] as? String
        nonisolated(unsafe) let taken = object
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let id {
                    self.lock.lock()
                    let reply = self.replies.removeValue(forKey: id)
                    self.lock.unlock()
                    reply?(taken["error"] == nil ? taken["result"] as? [String: Any] ?? [:] : nil)
                } else if let session, let method = taken["method"] as? String {
                    self.lock.lock()
                    let listener = self.listeners[session]
                    self.lock.unlock()
                    listener?(method, taken["params"] as? [String: Any] ?? [:])
                }
            }
        }
    }

    /// Sends one command, to the browser or to `session`. `done` gets the result, nil when the engine refused it; it is not called when the engine never answers.
    func send(_ method: String, _ params: [String: Any] = [:], session: String? = nil, done: (@MainActor ([String: Any]?) -> Void)? = nil) {
        guard let ours else { return }
        lock.lock()
        lastID += 1
        let id = lastID
        if let done { replies[id] = done }
        lock.unlock()
        var message: [String: Any] = ["id": id, "method": method, "params": params]
        if let session { message["sessionId"] = session }
        guard var bytes = try? JSONSerialization.data(withJSONObject: message) else { return }
        bytes.append(0)
        writer.async {
            bytes.withUnsafeBytes { raw in
                var sent = 0
                while sent < raw.count {
                    let count = write(ours.write, raw.baseAddress! + sent, raw.count - sent)
                    if count < 0, errno == EINTR { continue }
                    if count <= 0 { return }
                    sent += count
                }
            }
        }
    }

    func listen(to session: String, _ listener: @escaping @MainActor (String, [String: Any]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        listeners[session] = listener
    }

    func forget(session: String) {
        lock.lock()
        defer { lock.unlock() }
        listeners[session] = nil
    }
}
