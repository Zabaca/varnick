import Foundation
import VarnickPeer

// `make check-titles`: the rules of the title Varnick writes for a session with no name of its own (ADR 0051, `SessionTitleRules`): which sessions are
// asked for a title and from which block, when a kept title is written again or dropped, and what reply is taken for a title. Made-up sessions only, no
// Varnick, no model and no database. Neither Varnick nor this package has a test target; this is how `check-slots` checks the slot function. One `error:`
// line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-titles: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

let text = String(repeating: "Person: fix the login redirect. Assistant: it loops on the callback. ", count: 2)
// The app passes the summaries' own test for `hasSubstance` (`SessionSummaries.Block.hasSubstance`, 60 characters); here it stands in for it.
func block(_ input: String = text, full: Bool = false, reply: Bool = true) -> SessionTitleRules.Block {
    SessionTitleRules.Block(input: input, isFull: full, hasSubstance: input.count >= 60, hasReply: reply)
}
func session(_ id: String, own: Bool = true, tab: Bool = false, named: Bool = false, blocks: [SessionTitleRules.Block] = [block()], last: Int64 = 100)
    -> SessionTitleRules.Listed {
    SessionTitleRules.Listed(id: id, own: own, tabNamed: tab, transcriptNamed: named, blocks: blocks, last: last)
}
func plan(_ sessions: [SessionTitleRules.Listed], kept: [String: SessionTitleRules.Kept] = [:]) -> SessionTitleRules.Plan {
    SessionTitleRules.plan(sessions, kept: kept)
}
func ids(_ plan: SessionTitleRules.Plan) -> [String] { plan.pending.map(\.id) }

// MARK: Which sessions want a title

expect("a session with one exchange and no name is asked for a title", ids(plan([session("a")])) == ["a"])
expect("its title is written from that first, open block", plan([session("a")]).pending.first?.prompt.contains(text) == true)
expect("it is asked for with no full block counted", plan([session("a")]).pending.first?.completed == 0)
expect("a session with no blocks has nothing to name", ids(plan([session("a", blocks: [])])).isEmpty)
expect("a block too short to name is left", ids(plan([session("a", blocks: [block("Person: hi")])])).isEmpty)
expect("an exchange with no reply of Claude's yet is left", ids(plan([session("a", blocks: [block(reply: false)])])).isEmpty)
expect("a /rename name or a title of Claude's keeps Varnick from writing", ids(plan([session("a", named: true)])).isEmpty)
expect("a ⌘⇧R name keeps Varnick from writing", ids(plan([session("a", tab: true)])).isEmpty)
expect("a paired Mac's session is left to its host", ids(plan([session("a", own: false)])).isEmpty)
expect("a session with a tab name and a title of Claude's is left", ids(plan([session("a", tab: true, named: true)])).isEmpty)

// MARK: Again, from the latest block

let full1 = block("Person: first block. " + text, full: true)
let full2 = block("Person: second block. " + text, full: true)
let open3 = block("Person: third, open block. " + text)
let kept0 = SessionTitleRules.Kept(completed: 0, title: "Fix login redirect loop")
expect("a kept title stands while no further block completes", ids(plan([session("a", blocks: [block()])], kept: ["a": kept0])).isEmpty)
let afterOne = plan([session("a", blocks: [full1, open3])], kept: ["a": kept0])
expect("the first block completing writes it again", ids(afterOne) == ["a"] && afterOne.pending[0].completed == 1)
expect("from that full block, not the open one", afterOne.pending[0].prompt.contains("first block") && !afterOne.pending[0].prompt.contains("third"))
let kept1 = SessionTitleRules.Kept(completed: 1, title: "x")
expect("a title written at one full block stands at one", ids(plan([session("a", blocks: [full1, open3])], kept: ["a": kept1])).isEmpty)
let afterTwo = plan([session("a", blocks: [full1, full2, open3])], kept: ["a": kept1])
expect("a further block completing writes it again, from the latest full block",
       ids(afterTwo) == ["a"] && afterTwo.pending[0].completed == 2 && afterTwo.pending[0].prompt.contains("second block")
       && !afterTwo.pending[0].prompt.contains("first block"))
expect("a session whose full block fills while it is the only one is written again from it",
       ids(plan([session("a", blocks: [full1])], kept: ["a": kept0])) == ["a"])
expect("a first sight of a long session names it from its latest full block",
       plan([session("a", blocks: [full1, full2, open3])]).pending.first.map { $0.completed == 2 && $0.prompt.contains("second block") } == true)
expect("a try that gave no title is not repeated before another block completes",
       ids(plan([session("a")], kept: ["a": SessionTitleRules.Kept(completed: 0, title: "")])).isEmpty)
expect("a count that fell (a short exchange merged back) writes nothing", ids(plan([session("a")], kept: ["a": kept1])).isEmpty)
expect("a latest full block too short to name leaves the title as it is",
       ids(plan([session("a", blocks: [block("Person: x", full: true)])], kept: ["a": kept0])).isEmpty)

// MARK: Which kept titles stay

let kept = ["a": kept0, "b": kept0, "c": kept0, "d": kept0, "gone": kept0]
let rules = plan([session("a"), session("b", named: true), session("c", own: false), session("d", tab: true)], kept: kept)
expect("a title stays for a session with no name", rules.keep.contains("a"))
expect("a title goes once a /rename name or a title of Claude's names the session", !rules.keep.contains("b"))
expect("a title goes for a session that is a paired Mac's", !rules.keep.contains("c"))
expect("a title stays under a tab's name, which can be cleared", rules.keep.contains("d"))
expect("a title goes with its session", !rules.keep.contains("gone"))
expect("the rule for keeping is the same one", SessionTitleRules.keeps(own: true, transcriptNamed: false)
       && !SessionTitleRules.keeps(own: true, transcriptNamed: true) && !SessionTitleRules.keeps(own: false, transcriptNamed: false))

// MARK: The order

let order = plan([session("old", last: 10), session("new", last: 300), session("mid", last: 200), session("tie-b", last: 5), session("tie-a", last: 5)])
expect("the sessions used last are asked first, ties by id", ids(order) == ["new", "mid", "old", "tie-a", "tie-b"], "\(ids(order))")

// MARK: The reply

func parsed(_ reply: String) -> String { SessionTitleRules.parse(reply) }
expect("a plain title is taken as it is", parsed("Fix login redirect loop") == "Fix login redirect loop")
expect("a trailing newline is no second line", parsed("Fix login redirect loop\n") == "Fix login redirect loop")
expect("blank lines around it are no second line", parsed("\n\nFix login redirect loop\n\n") == "Fix login redirect loop")
expect("quotes are taken off", parsed("\"Fix login redirect loop\"") == "Fix login redirect loop")
expect("curly quotes are taken off", parsed("“Fix login redirect loop”") == "Fix login redirect loop")
expect("a closing full stop is taken off", parsed("Fix login redirect loop.") == "Fix login redirect loop")
expect("a label is taken off", parsed("Title: Fix login redirect loop") == "Fix login redirect loop")
expect("a label in another case is taken off", parsed("TITLE: Fix login redirect loop") == "Fix login redirect loop")
expect("bold marks and backticks are taken off", parsed("**Fix login redirect loop**") == "Fix login redirect loop" && parsed("`Fix login`") == "Fix login")
expect("an ellipsis is not left as a dot", !parsed("Fix login redirect...").hasSuffix("."))
expect("two lines are refused", parsed("Fix login redirect loop\nThe user was fixing a redirect.") == "")
expect("a list is refused", parsed("- Fix login\n- Plan trip") == "")
expect("an empty reply is refused", parsed("") == "" && parsed("  \n ") == "")
expect("a sentence of a dozen words is refused", parsed("This conversation is about fixing a login redirect loop in the app today") == "")
expect("ten words are allowed", parsed("Fix the login redirect loop in the web app today") == "Fix the login redirect loop in the web app today")
expect("a line over the character limit is refused", parsed(String(repeating: "abcdefgh ", count: 8)) == "")
expect("an address is refused", parsed("Open https://example.test/login") == "")
expect("a refusal is refused", parsed("I'm sorry, I can't title this") == "" && parsed("I cannot help with that") == "")
expect("an introduction is refused", parsed("Here is a title for the conversation") == "" && parsed("Sure, here you go") == "")
expect("a title that begins like a word list entry is kept", parsed("Surefire test config fix") == "Surefire test config fix")
expect("a title about an I-word is kept", parsed("Icarus build pipeline fix") == "Icarus build pipeline fix")
expect("only a label is refused", parsed("Title:") == "" && parsed("\"\"") == "")

// MARK: What a paired Mac is sent (`PeerRowStamp`)

struct Row { let id: String; var modified: Int64; var titledAt: Int64 = 0; var changed: Int64 { max(modified, titledAt) } }
func ask(_ rows: [Row], since: Int64?, passStart: Int64?) -> (sent: [String], stamp: Int64) {
    (rows.filter { PeerRowStamp.isSent(changed: $0.changed, since: since) }.map(\.id).sorted(),
     PeerRowStamp.stamp(changed: rows.map(\.changed), modified: rows.map(\.modified), passStart: passStart))
}
// A pass of the transcripts began at 1000 and read a (changed at 900) and b (950); c changes at 1050, after it began, and is not read until the next pass.
var rows = [Row(id: "a", modified: 900), Row(id: "b", modified: 950)]
let first = ask(rows, since: nil, passStart: 1000)
expect("a first read takes every row", first.sent == ["a", "b"])
expect("its stamp is the newest change", first.stamp == 950)
// A title is written for b at 1100, after the pass.
rows[1].titledAt = 1100
let second = ask(rows, since: first.stamp, passStart: 1000)
expect("a title written with the transcript standing still is sent", second.sent == ["b"])
expect("the stamp is held to the pass's start, not the title's time", second.stamp == 1000)
expect("without the hold the stamp would pass c, which the pass has not read",
       !PeerRowStamp.isSent(changed: 1050, since: PeerRowStamp.stamp(changed: rows.map(\.changed), modified: rows.map(\.modified), passStart: nil)))
// The next pass began at 1200 and reads c.
rows.append(Row(id: "c", modified: 1050))
let third = ask(rows, since: second.stamp, passStart: 1200)
expect("a transcript that changed between the pass and the title is sent", third.sent == ["b", "c"], "\(third.sent)")
expect("the stamp is the newest change once a later pass has read everything", third.stamp == 1100)
// Two more titles in one sync, then a pass that read nothing new: nothing but the newest row is asked for again, and that is the one row any stamp resends.
rows.append(Row(id: "d", modified: 800, titledAt: 1110))
rows.append(Row(id: "e", modified: 700, titledAt: 1120))
let fourth = ask(rows, since: third.stamp, passStart: 1300)
expect("the two new titles are sent", fourth.sent == ["b", "d", "e"], "\(fourth.sent)")
let settled = ask(rows, since: fourth.stamp, passStart: 1400)
expect("then only the newest row is sent again, not every titled one", settled.sent == ["e"] && settled.stamp == 1120, "\(settled.sent)")
expect("and the same on every ask after", ask(rows, since: settled.stamp, passStart: 1500).sent == ["e"])
expect("a database with no pass recorded stamps as it did before titles", PeerRowStamp.stamp(changed: [5, 9, 7], modified: [5, 9, 7], passStart: nil) == 9)
expect("no rows stamp zero", PeerRowStamp.stamp(changed: [], modified: [], passStart: 100) == 0)

// A pass start that stopped moving at 1000 (a relay of this build beside an app from before it) while transcripts are read up to 5000, and a title
// written long before at 1100: the stamp follows the transcripts, so an ask resends the newest row and not everything since 1000.
let stale = [Row(id: "a", modified: 4000), Row(id: "b", modified: 4500), Row(id: "c", modified: 5000), Row(id: "t", modified: 900, titledAt: 1100)]
let frozen = ask(stale, since: nil, passStart: 1000)
expect("a stale pass start does not hold the stamp", frozen.stamp == 5000, "\(frozen.stamp)")
expect("and the next ask resends the newest row only", ask(stale, since: frozen.stamp, passStart: 1000).sent == ["c"])
expect("a stale pass start with a transcript read since moves the stamp on",
       ask(stale + [Row(id: "d", modified: 6000)], since: frozen.stamp, passStart: 1000).stamp == 6000)
// The hold still works while the pass start is current: a transcript dated before the newest read one's, after the pass began, stays asked for.
expect("a current pass start still holds a title's time back from a later transcript",
       PeerRowStamp.stamp(changed: [950, 1100], modified: [950, 900], passStart: 1000) == 1000)
// What the newest-transcript term gives up: a transcript read in a pass that began before another's date and changed after it was read.
let raced = PeerRowStamp.stamp(changed: [1010, 1100], modified: [1010, 900], passStart: 1000)
expect("a transcript dated after the pass began lifts the stamp to its date, as it did before titles", raced == 1010, "\(raced)")

// MARK: A paired Mac's row

let marked = PeerSessionRow(id: "i", folder: "/f", title: "Fix login", prompts: ["p"], first: 1, last: 2, modified: 3, titleWritten: true)
let plain = PeerSessionRow(id: "i", folder: "/f", title: "Fix login", prompts: ["p"], first: 1, last: 2, modified: 3)
let markedJSON = (try? JSONEncoder().encode(marked)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
let plainJSON = (try? JSONEncoder().encode(plain)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
expect("a written title's row carries the mark", markedJSON.contains("\"titleWritten\":true"), markedJSON)
expect("any other row carries no key, so it is the row an older build sent", !plainJSON.contains("titleWritten"), plainJSON)
expect("the mark round-trips", (try? JSONDecoder().decode(PeerSessionRow.self, from: Data(markedJSON.utf8))) == marked)
expect("a row from a build that sends no mark reads as none", (try? JSONDecoder().decode(PeerSessionRow.self, from: Data(plainJSON.utf8)))?.titleWritten == nil)
// The shape of a row before the mark, decoded as an older build decodes it (a plain JSONDecoder): the mark is skipped and the title is read.
struct RowBeforeTheMark: Decodable { var id: String; var folder: String; var title: String; var agent: String?; var prompts: [String]
    var replies: [String]?; var first: Int64; var last: Int64; var modified: Int64 }
let older = try? JSONDecoder().decode(RowBeforeTheMark.self, from: Data(markedJSON.utf8))
expect("an older build decodes a marked row and shows its title", older?.title == "Fix login" && older?.id == "i")
expect("a written title is embedded under the first line, here and on a paired Mac that reads the mark",
       SessionTitleRules.embedTitle(titleWritten: true, firstLine: "first prompt line") == "first prompt line")
expect("any other title is embedded as it is", SessionTitleRules.embedTitle(titleWritten: false, firstLine: "first prompt line") == nil)
expect("no stamp takes every row", PeerRowStamp.isSent(changed: 0, since: nil))

// MARK: A closed tab's saved title

func closed(_ saved: String, _ written: String? = "Fix login redirect loop", renamed: Bool = false, tab: String? = nil, named: Bool = false,
            read: Bool = true, open: Bool = false) -> String? {
    SessionTitleRules.closedTitle(saved: saved, written: written, renamed: renamed, tabName: tab, conversationNamed: named, transcriptRead: read, paneOpen: open)
}
expect("an agent's name saved with a closed tab gives way to the written title", closed("agent-name") == "Fix login redirect loop")
expect("so does an empty saved title or a first prompt", closed("") == "Fix login redirect loop" && closed("fix the login redirect") == "Fix login redirect loop")
expect("an older written title is replaced by the newer", closed("Old title") == "Fix login redirect loop")
expect("a title already the written one is left alone", closed("Fix login redirect loop") == nil)
expect("a conversation with no written title is left alone", closed("agent-name", nil) == nil && closed("agent-name", "") == nil)
expect("a /rename name saved with the record stays", closed("My name", renamed: true) == nil)
expect("a one-pane tab's name, which its record saved as its title, stays", closed("Tab name", tab: "Tab name") == nil)
expect("a tab's name does not keep another pane's agent name", closed("agent-name", tab: "Tab name") == "Fix login redirect loop")
expect("an empty tab name is no name", closed("agent-name", tab: "") == "Fix login redirect loop")
// A conversation a tab was ever named for (`session_names`) keeps what it was saved as: X was held by a tab named "Payments", left by /clear, and the tab
// was renamed "Refunds", so X's entry says "Payments" and matches neither the tab's name now nor the written title; search still names X "Payments".
expect("an entry saved under an earlier tab name stays", closed("Payments", tab: "Refunds", named: true) == nil)
expect("a conversation no tab named is corrected whatever the tab is called now", closed("agent-name", tab: "Refunds", named: false) == "Fix login redirect loop")
// The launch case: W was written, then Claude titled the session C, the tab closed (C saved) and Varnick quit before a sync read C. The database still
// has W and no title of Claude's for it, but its transcript is newer than the sync's read of it.
expect("a title of Claude's the database has not read is not replaced", closed("Claude's title", read: false) == nil)
expect("nor an agent's name, until the transcript is read", closed("agent-name", read: false) == nil)
expect("once the sync has read it the database lists no written title for it, so nothing is replaced", closed("Claude's title", nil, read: true) == nil)
// A pane still open on the conversation writes its own entry back at every save, so a correction would be saved again at every sync.
expect("an open pane's conversation is never corrected in its tab's history", closed("agent-name", open: true) == nil)
expect("a past conversation of the same tab is", closed("agent-name", open: false) == "Fix login redirect loop")
// Nothing to do is nothing to save: a second pass over what the first corrected finds no change.
let once = closed("agent-name")
expect("a corrected title is left alone by the next sync", once != nil && closed(once ?? "") == nil)

// MARK: The prompt

let prompt = SessionTitleRules.prompt(input: text)
expect("the prompt carries the block", prompt.hasSuffix(text))
expect("the prompt asks for one line", prompt.contains("on one line"))

print("check-titles: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
