import Foundation
import VarnickPeer

// `make check-download`: the notes a page pane shows for a download its engine hook never hears of, because a session driving the page over CDP set its own download
// behavior (`PageDownloadEvents`, `PageDownloadLedger`). Made-up CDP messages and times, no Varnick, no engine and no CDP. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-download: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
func at(_ seconds: Double) -> Date { t0.addingTimeInterval(seconds) }

func message(_ method: String, _ params: [String: Any]) -> String {
    String(data: try! JSONSerialization.data(withJSONObject: ["method": method, "params": params]), encoding: .utf8)!
}
func began(_ guid: String = "g1", url: String = "https://example.com/report.pdf", name: String = "report.pdf", frame: String = "F1") -> PageDownloadEvents.Event {
    PageDownloadEvents.parse(message("Browser.downloadWillBegin", ["guid": guid, "url": url, "suggestedFilename": name, "frameId": frame]))!
}
func progress(_ received: Int64, of total: Int64 = 30_000_000, _ state: String = "inProgress", file: String? = nil, guid: String = "g1") -> PageDownloadEvents.Event {
    var params: [String: Any] = ["guid": guid, "receivedBytes": received, "totalBytes": total, "state": state]
    if let file { params["filePath"] = file }
    return PageDownloadEvents.parse(message("Browser.downloadProgress", params))!
}

// Reading the messages.
expect("a begin", began() == .began(guid: "g1", url: "https://example.com/report.pdf", name: "report.pdf", frame: "F1"))
expect("a progress", progress(1_000_000) == .progress(guid: "g1", received: 1_000_000, total: 30_000_000, state: .inProgress, file: nil))
expect("a completion with its file", progress(30_000_000, "completed", file: "/tmp/x/report.pdf") == .progress(guid: "g1", received: 30_000_000, total: 30_000_000, state: .completed, file: "/tmp/x/report.pdf"))
expect("a reply is no event", PageDownloadEvents.parse("{\"id\":1,\"result\":{}}") == nil)
expect("another domain's event", PageDownloadEvents.parse(message("Page.frameNavigated", ["guid": "g1"])) == nil)
expect("text that is not JSON", PageDownloadEvents.parse("not json") == nil)
expect("a progress with a state it doesn't know", PageDownloadEvents.parse(message("Browser.downloadProgress", ["guid": "g", "state": "paused"])) == nil)

// A download no hook was asked about (a CDP client took over the download behavior): its note comes once the grace is over, then progress and its end.
do {
    var ledger = PageDownloadLedger()
    expect("a begin alone shows nothing yet", ledger.feed(began(), now: at(0)).isEmpty)
    expect("it waits for the hook", ledger.hasWaiting)
    expect("progress inside the grace shows nothing", ledger.feed(progress(2_000_000), now: at(0.2)).isEmpty)
    expect("still nothing before the grace is over", ledger.settle(now: at(0.4)).isEmpty)
    let first = ledger.settle(now: at(0.6))
    expect("the first note after the grace", first.count == 1 && first[0].stage == .started && first[0].frame == "F1" && first[0].guid == "g1", "\(first)")
    expect("it says the name and the size", first.first?.line == "Downloading report.pdf, 30 MB", first.first?.line ?? "")
    expect("it has a bar at nothing", first.first?.fraction == 0)
    expect("nothing is waiting now", !ledger.hasWaiting)
    expect("progress too soon after is dropped", ledger.feed(progress(5_000_000), now: at(0.8)).isEmpty)
    let middle = ledger.feed(progress(15_000_000), now: at(1.3))
    expect("progress after the interval", middle.count == 1 && middle[0].stage == .receiving && middle[0].fraction == 0.5, "\(middle)")
    expect("it says how far", middle.first?.line.hasSuffix("(50%)") == true && middle.first?.line.hasPrefix("Downloading report.pdf, ") == true, middle.first?.line ?? "")
    let done = ledger.feed(progress(30_000_000, "completed", file: "/Users/someone/Downloads/report.pdf"), now: at(1.31))
    expect("an end is told at once", done.count == 1 && done[0].stage == .ended && done[0].file == "/Users/someone/Downloads/report.pdf", "\(done)")
    expect("it says where it is", done.first?.line == "Saved report.pdf in Downloads.", done.first?.line ?? "")
    expect("an end is told once", ledger.feed(progress(30_000_000, "completed", file: "/Users/someone/Downloads/report.pdf"), now: at(2)).isEmpty)
}

// The hook put a note over it: the watcher adds none, whichever hears of the download first.
do {
    var ledger = PageDownloadLedger()
    ledger.hookSaw(url: "https://example.com/report.pdf", now: at(0))
    expect("hook first: nothing at the begin", ledger.feed(began(), now: at(0.1)).isEmpty)
    expect("hook first: nothing waits", !ledger.hasWaiting)
    expect("hook first: no progress note", ledger.feed(progress(15_000_000), now: at(2)).isEmpty)
    expect("hook first: no end note", ledger.feed(progress(30_000_000, "completed", file: "/Users/someone/Downloads/report.pdf"), now: at(3)).isEmpty)
    expect("hook first: nothing left to settle", ledger.settle(now: at(10)).isEmpty)
}
do {
    var ledger = PageDownloadLedger()
    _ = ledger.feed(began(), now: at(0))
    ledger.hookSaw(url: "https://example.com/report.pdf", now: at(0.3))
    expect("begin first: the hook's claim inside the grace", ledger.settle(now: at(0.6)).isEmpty)
    expect("begin first: no end note", ledger.feed(progress(30_000_000, "completed", file: "/Users/someone/Downloads/report.pdf"), now: at(1)).isEmpty)
}
do {
    var ledger = PageDownloadLedger()
    _ = ledger.feed(began(), now: at(0))
    let shown = ledger.settle(now: at(0.6))
    ledger.hookSaw(url: "https://example.com/report.pdf", now: at(0.7))
    expect("a hook that hears of it after the grace is too late for a note already shown", shown.count == 1)
}

// A claim is taken once; another address is another download.
do {
    var ledger = PageDownloadLedger()
    ledger.hookSaw(url: "https://example.com/a.zip", now: at(0))
    _ = ledger.feed(began("g1", url: "https://example.com/a.zip", name: "a.zip"), now: at(0))
    _ = ledger.feed(began("g2", url: "https://example.com/a.zip", name: "a.zip"), now: at(0.1))
    let notes = ledger.settle(now: at(1))
    expect("the same address twice is two downloads, one the hook's", notes.count == 1 && notes[0].guid == "g2", "\(notes)")
}
do {
    var ledger = PageDownloadLedger()
    ledger.hookSaw(url: "https://example.com/other.zip", now: at(0))
    _ = ledger.feed(began(), now: at(0))
    expect("another address is not claimed", ledger.settle(now: at(1)).count == 1)
}
do {
    var ledger = PageDownloadLedger()
    ledger.hookSaw(url: "https://example.com/report.pdf", now: at(0))
    _ = ledger.feed(began(), now: at(60))
    expect("a claim older than the memory is gone", ledger.settle(now: at(61)).count == 1)
}

// Ends and odd shapes.
do {
    var ledger = PageDownloadLedger()
    _ = ledger.feed(began(), now: at(0))
    _ = ledger.feed(progress(30_000_000, "completed", file: "/tmp/p/report.pdf"), now: at(0.1))
    let notes = ledger.settle(now: at(0.6))
    expect("a download over inside the grace says only its end", notes.count == 1 && notes[0].stage == .ended && notes[0].line == "Saved report.pdf in p.", "\(notes)")
}
do {
    var ledger = PageDownloadLedger()
    _ = ledger.feed(began(), now: at(0))
    _ = ledger.settle(now: at(0.6))
    let cancelled = ledger.feed(progress(1_000_000, "canceled"), now: at(1))
    expect("a cancelled one", cancelled.count == 1 && cancelled[0].stage == .ended && cancelled[0].file == nil && cancelled[0].line.hasPrefix("Didn't save report.pdf"), "\(cancelled)")
}
do {
    var ledger = PageDownloadLedger()
    _ = ledger.feed(began(name: ""), now: at(0))
    let first = ledger.settle(now: at(0.6))
    expect("no size known, no name suggested", first.first?.line == "Downloading the download" && first.first?.fraction == nil, first.first?.line ?? "")
    let some = ledger.feed(progress(2_000_000, of: 0), now: at(1.2))
    expect("progress with no total", some.first?.line.hasSuffix("so far") == true && some.first?.fraction == nil, some.first?.line ?? "")
}
expect("progress for a download never begun", { var l = PageDownloadLedger(); return l.feed(progress(5, guid: "zz"), now: at(0)).isEmpty }())

print("check-download: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
