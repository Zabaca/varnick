import Foundation

/// What a child is handed of this process's descriptors, and what is read back from one.
///
/// SwiftTerm starts a pane with `forkpty` and `execve`, which pass on every descriptor not marked close-on-exec: a pane
/// that got a pipe's write end kept the pipe's reader waiting for as long as the pane lived. On a Mac `Process` and
/// `PtyClient` pass a child only what they name; on Linux `PtyClient` passes on what isn't marked.
public enum Descriptors {
    /// macOS has no `pipe2`, so a pipe is made and marked under the lock a pane's fork takes.
    private static let lock = NSLock()

    /// A `Pipe` no pane is handed.
    public static func pipe() -> Pipe {
        lock.lock()
        defer { lock.unlock() }
        let pipe = Pipe()
        mark(pipe.fileHandleForReading.fileDescriptor)
        mark(pipe.fileHandleForWriting.fileDescriptor)
        return pipe
    }

    #if canImport(Darwin)
    /// Runs `fork`, which starts a pane, with every open descriptor past the standard three marked, whoever opened it:
    /// sockets, files and the other panes' ptys stay this process's.
    public static func forkingPane<T>(_ fork: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        let each = Int32(MemoryLayout<proc_fdinfo>.stride)
        // Room to spare for what other threads open between the two calls.
        var open = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(max(0, proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, nil, 0)) / each) + 64)
        let filled = proc_pidinfo(getpid(), PROC_PIDLISTFDS, 0, &open, Int32(open.count) * each)
        for entry in open.prefix(Int(max(0, filled) / each)) where entry.proc_fd > STDERR_FILENO { mark(entry.proc_fd) }
        return fork()
    }
    #endif

    private static func mark(_ descriptor: Int32) {
        let flags = fcntl(descriptor, F_GETFD)
        if flags >= 0, flags & FD_CLOEXEC == 0 { _ = fcntl(descriptor, F_SETFD, flags | FD_CLOEXEC) }
    }

    /// All a child wrote on `pipe`, once it has ended; `ended` is signalled by its `terminationHandler`. The end of the pipe
    /// alone isn't waited for: whatever still holds the write end, a process the child left for one, withholds it.
    /// On a Mac: Linux's Foundation reports the exit itself only once what the child left has gone.
    public static func output(of pipe: Pipe, ended: DispatchSemaphore) -> Data {
        let descriptor = pipe.fileHandleForReading.fileDescriptor
        _ = fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        var exited = false
        // Taken after the exit: far more than a pipe holds, so all the child left there, yet not for ever from one that writes on.
        var after = 1024 * 1024
        while after > 0 {
            // Looked at before the read, so an empty pipe after an exit seen here has had all the child wrote.
            if !exited { exited = ended.wait(timeout: .now()) == .success }
            let count = read(descriptor, &buffer, buffer.count)
            if count > 0 {
                data.append(contentsOf: buffer[0..<count])
                if exited { after -= count }
            } else if count == 0 {
                break
            } else if errno == EAGAIN, !exited {
                var waiting = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
                _ = poll(&waiting, 1, 50)
            } else if errno != EINTR {
                break
            }
        }
        if !exited { ended.wait() }
        return data
    }
}
