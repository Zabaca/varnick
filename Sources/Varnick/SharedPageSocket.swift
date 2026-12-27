import Foundation
import VarnickPeer

/// The owner-only Unix socket the Phone page server reaches shared pages through (ADR 0064): one connection a viewer, lines of JSON both ways. Like the peer
/// socket, only this user can open it. The server has decided who the viewer is (`PhonePage/sharing.ts`); the app checks that against its own lists again.
final class SharedPageSocket: @unchecked Sendable {
    /// In the support folder, nil when the path is over what a socket holds.
    static var path: String? {
        let path = SupportFolder.url.appendingPathComponent("share.sock").path
        return path.utf8.count <= PeerSocket.pathLimit ? path : nil
    }

    /// The longest line read: a chunk of a file the viewer sends is the largest, under the page server's own limit on a message.
    private static let maxLine = 2_000_000
    /// The most bytes waiting to be written before a connection that doesn't read is dropped: several frames.
    private static let maxWaiting = 24_000_000

    /// One viewer's connection. Lines are written in order off the main thread; `close` is safe to call twice.
    final class Channel: @unchecked Sendable {
        private let fd: Int32
        private let writer = DispatchQueue(label: "varnick.share-channel")
        private let lock = NSLock()
        private var waiting = 0
        private var closed = false

        fileprivate init(fd: Int32) { self.fd = fd }

        func send(_ object: [String: Any]) {
            guard var data = try? JSONSerialization.data(withJSONObject: object) else { return }
            data.append(UInt8(ascii: "\n"))
            lock.lock()
            guard !closed else { return lock.unlock() }
            waiting += data.count
            let behind = waiting > SharedPageSocket.maxWaiting
            lock.unlock()
            if behind { return close() }
            writer.async { [self, data] in
                data.withUnsafeBytes { raw in
                    var sent = 0
                    while sent < raw.count {
                        let count = Darwin.write(fd, raw.baseAddress! + sent, raw.count - sent)
                        if count < 0, errno == EINTR { continue }
                        if count <= 0 { return }
                        sent += count
                    }
                }
                lock.lock()
                waiting -= data.count
                lock.unlock()
            }
        }

        /// Ends the connection once what was sent has gone; the reader then sees its end, and the descriptor is closed there.
        func close() {
            lock.lock()
            defer { lock.unlock() }
            guard !closed else { return }
            closed = true
            writer.async { [fd] in _ = shutdown(fd, SHUT_RDWR) }
        }

        fileprivate func release() {
            lock.lock()
            closed = true
            lock.unlock()
            writer.async { [fd] in _ = Darwin.close(fd) }
        }
    }

    private var listener: Int32 = -1
    private let opened: @MainActor (Channel, _ first: String) -> Void
    private let line: @MainActor (Channel, String) -> Void
    private let ended: @MainActor (Channel) -> Void

    init(opened: @escaping @MainActor (Channel, String) -> Void, line: @escaping @MainActor (Channel, String) -> Void, ended: @escaping @MainActor (Channel) -> Void) {
        self.opened = opened
        self.line = line
        self.ended = ended
    }

    /// Nil once listening, else why not. The caller holds the account's lock, so a socket file left there is this account's last Varnick's.
    func start() -> String? {
        guard let path = Self.path else { return "the socket path under Application Support is too long" }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: Array(path.utf8))
            buffer[path.utf8.count] = 0
        }
        try? FileManager.default.createDirectory(at: SupportFolder.url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return "no socket could be made (errno \(errno))" }
        _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
        guard bound, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            let failure = "\(path) couldn't be bound (errno \(errno))"
            close(fd)
            unlink(path)
            return failure
        }
        listener = fd
        Thread.detachNewThread { [weak self] in self?.accept(fd) }
        return nil
    }

    private func accept(_ listener: Int32) {
        while true {
            let fd = Darwin.accept(listener, nil, nil)
            if fd < 0 { if errno == EINTR { continue } else { return } }
            _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
            // The socket's mode already keeps other users out; this checks it anyway.
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(fd, &uid, &gid) == 0, uid == getuid() else { close(fd); continue }
            var none: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &none, socklen_t(MemoryLayout<Int32>.size))
            var limit = timeval(tv_sec: 10, tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            Thread.detachNewThread { [weak self] in self?.read(Channel(fd: fd), fd) }
        }
    }

    /// Reads one connection to its end. Each line is handed to the main thread and taken before the next is read, so a viewer can't queue more than it is served.
    private func read(_ channel: Channel, _ fd: Int32) {
        var buffer = [UInt8](repeating: 0, count: 1 << 16)
        var pending = Data()
        var first = true
        defer {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.ended(channel) } }
            channel.release()
        }
        while true {
            let count = Darwin.read(fd, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return }
            var start = 0
            for index in 0..<count where buffer[index] == UInt8(ascii: "\n") {
                pending.append(contentsOf: buffer[start..<index])
                start = index + 1
                let text = String(decoding: pending, as: UTF8.self), opening = first
                first = false
                pending.removeAll(keepingCapacity: true)
                DispatchQueue.main.sync { MainActor.assumeIsolated { opening ? self.opened(channel, text) : self.line(channel, text) } }
            }
            pending.append(contentsOf: buffer[start..<count])
            guard pending.count <= Self.maxLine else { return }
        }
    }
}
