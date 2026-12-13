import Foundation

/// Keeps the app's log (`~/Library/Logs/Varnick.log`) to a size: past `cap` it becomes `Varnick.1.log`, the older files move up one and the
/// one past `kept` goes, so the log and its older files stay under about `cap` times `kept + 1`. It had grown to 30 MB over two months.
public enum LogRotation {
    public static let cap: Int64 = 10 * 1024 * 1024
    public static let kept = 3
    /// How often the running app looks at the log's size, besides its start.
    public static let interval: TimeInterval = 3600

    /// The log's older files, newest first: `Varnick.1.log` to `Varnick.<kept>.log`.
    public static func older(_ log: URL, kept: Int = kept) -> [URL] {
        let folder = log.deletingLastPathComponent(), base = log.deletingPathExtension().lastPathComponent
        let suffix = log.pathExtension.isEmpty ? "" : "." + log.pathExtension
        return (0 ..< max(kept, 0)).map { folder.appendingPathComponent("\(base).\($0 + 1)\(suffix)") }
    }

    /// Moves the log aside when it is over `cap`, its older files up one, dropping the last. Whether it moved.
    @discardableResult
    public static func rotate(_ log: URL, cap: Int64 = cap, kept: Int = kept) -> Bool {
        var file = stat()
        guard kept > 0, stat(log.path, &file) == 0, Int64(file.st_size) > cap else { return false }
        let files = older(log, kept: kept)
        unlink(files[kept - 1].path)
        for index in stride(from: kept - 1, to: 0, by: -1) { rename(files[index - 1].path, files[index].path) }
        return rename(log.path, files[0].path) == 0
    }

    /// Turns the log over when this process's standard error is that file, then points standard error, and standard output when it was the
    /// log too, at a fresh one. A Varnick started from a terminal writes elsewhere and leaves the file alone. A child started before (zmx, a
    /// pane's program) keeps writing to the file it holds, now `Varnick.1.log`.
    @discardableResult
    public static func rotateStandardError(_ log: URL, cap: Int64 = cap, kept: Int = kept) -> Bool {
        guard isLog(STDERR_FILENO, log) else { return false }
        let outputToo = isLog(STDOUT_FILENO, log)
        guard rotate(log, cap: cap, kept: kept) else { return false }
        let descriptor = open(log.path, O_WRONLY | O_APPEND | O_CREAT | O_CLOEXEC, 0o600)
        // Not opened: the process keeps writing to the moved file, as before.
        guard descriptor >= 0 else { return true }
        defer { close(descriptor) }
        // dup2 clears close-on-exec on the new descriptors, as `InstalledApp.redirectOutput` relies on.
        if outputToo { dup2(descriptor, STDOUT_FILENO) }
        dup2(descriptor, STDERR_FILENO)
        return true
    }

    private static func isLog(_ descriptor: Int32, _ log: URL) -> Bool {
        var held = stat(), file = stat()
        return fstat(descriptor, &held) == 0 && stat(log.path, &file) == 0 && held.st_dev == file.st_dev && held.st_ino == file.st_ino
    }
}
