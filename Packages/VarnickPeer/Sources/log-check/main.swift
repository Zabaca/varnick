import Foundation
import VarnickPeer

// `make check-log`: the app log's rotation (`LogRotation`, Packages/VarnickPeer) in a scratch folder, with no Varnick: the older files' names, when the log moves
// and how its older files move up, and that only a log this process writes its standard error to is turned over, the next lines going to a fresh file; and
// when a repeated failure is logged (`FailureRuns`).
// Neither Varnick nor this package has a test target; this is how `check-update` works. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-log: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("log-check-\(UUID().uuidString)", isDirectory: true)
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }
let log = folder.appendingPathComponent("Varnick.log")
func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
func put(_ value: String, _ url: URL) { try? Data(value.utf8).write(to: url) }

// MARK: Names

expect("the older files are numbered before the extension, newest first",
       LogRotation.older(log, kept: 3).map(\.lastPathComponent) == ["Varnick.1.log", "Varnick.2.log", "Varnick.3.log"])
expect("none kept is no older file", LogRotation.older(log, kept: 0).isEmpty)

// MARK: Moving

expect("no log moves nothing", !LogRotation.rotate(log, cap: 10, kept: 3))
put("short\n", log)
expect("a log under the cap stays", !LogRotation.rotate(log, cap: 10, kept: 3) && text(log) == "short\n")
put("first log, over the cap\n", log)
expect("a log over the cap moves to .1", LogRotation.rotate(log, cap: 10, kept: 2) && text(log) == nil
       && text(LogRotation.older(log, kept: 2)[0]) == "first log, over the cap\n")
put("second log, over the cap\n", log)
expect("the next one moves .1 up to .2", LogRotation.rotate(log, cap: 10, kept: 2)
       && LogRotation.older(log, kept: 2).map(text) == ["second log, over the cap\n", "first log, over the cap\n"])
put("third log, over the cap\n", log)
expect("past the files kept the oldest goes", LogRotation.rotate(log, cap: 10, kept: 2)
       && LogRotation.older(log, kept: 2).map(text) == ["third log, over the cap\n", "second log, over the cap\n"]
       && !FileManager.default.fileExists(atPath: folder.appendingPathComponent("Varnick.3.log").path))
put("over the cap, nothing kept\n", log)
expect("with none kept the log stays", !LogRotation.rotate(log, cap: 10, kept: 0) && text(log) == "over the cap, nothing kept\n")

// MARK: This process's standard error

for file in [log] + LogRotation.older(log, kept: 2) { try? FileManager.default.removeItem(at: file) }
put("another process's log, over the cap\n", log)
expect("a log that isn't this process's standard error is left alone", !LogRotation.rotateStandardError(log, cap: 10, kept: 2)
       && text(log) == "another process's log, over the cap\n")

let savedError = dup(STDERR_FILENO), savedOutput = dup(STDOUT_FILENO)
let opened = open(log.path, O_WRONLY | O_APPEND)
dup2(opened, STDERR_FILENO)
close(opened)
let errorMoved = LogRotation.rotateStandardError(log, cap: 10, kept: 2)
FileHandle.standardError.write(Data("after the move\n".utf8))
let afterError = (text(log), text(LogRotation.older(log, kept: 2)[0]))
// A log under the cap is this process's and stays.
let underCap = !LogRotation.rotateStandardError(log, cap: 1_000, kept: 2)
dup2(savedError, STDERR_FILENO)
expect("this process's log over the cap moves", errorMoved)
expect("the next lines go to a fresh log, the earlier ones stay in .1", afterError.0 == "after the move\n"
       && afterError.1 == "another process's log, over the cap\n", "\(afterError)")
expect("under the cap this process's log stays", underCap)

for file in [log] + LogRotation.older(log, kept: 2) { try? FileManager.default.removeItem(at: file) }
put("both streams' log, over the cap\n", log)
let both = open(log.path, O_WRONLY | O_APPEND)
dup2(both, STDERR_FILENO)
dup2(both, STDOUT_FILENO)
close(both)
let bothMoved = LogRotation.rotateStandardError(log, cap: 10, kept: 2)
FileHandle.standardOutput.write(Data("output\n".utf8))
FileHandle.standardError.write(Data("error\n".utf8))
dup2(savedError, STDERR_FILENO)
dup2(savedOutput, STDOUT_FILENO)
expect("standard output follows to the fresh log when it was the log too", bothMoved && text(log) == "output\nerror\n", "\(String(describing: text(log)))")

// MARK: Runs of failures

var runs = FailureRuns()
expect("a first failure begins a run and is logged", runs.failed("mac pages", "Can't reach it"))
expect("the same failure again is not", !runs.failed("mac pages", "Can't reach it"))
expect("another message in the same run is not either", !runs.failed("mac pages", "Didn't answer in time"))
expect("another key has its own run", runs.failed("mac sessions", "Can't reach it"))
let ended = runs.succeeded("mac pages")
expect("a success ends the run with its count and last failure", ended?.count == 3 && ended?.message == "Didn't answer in time", "\(String(describing: ended))")
expect("a success with no run says nothing", runs.succeeded("mac pages") == nil)
expect("after a success the next failure begins a run again", runs.failed("mac pages", "Can't reach it"))
runs.keep { $0 != "mac sessions" }
expect("a key no longer asked loses its run", runs.succeeded("mac sessions") == nil && runs.succeeded("mac pages") != nil)
expect("the end line names the count and the last failure",
       FailureRuns.endLine("a Mac's pages", count: 3, message: "Can't reach it") == "a Mac's pages again, after 3 failed tries (Can't reach it)"
       && FailureRuns.endLine("x", count: 1, message: "m") == "x again, after 1 failed try (m)")

if failures > 0 {
    FileHandle.standardError.write(Data("check-log: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-log: \(cases) cases passed")
