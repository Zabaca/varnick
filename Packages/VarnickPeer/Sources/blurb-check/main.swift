import Foundation
import VarnickPeer

// `make check-blurb`: what a session row of the launcher's list shows of a match (`SessionBlurb`, `SessionRowLayout`) over made-up sessions: the words searched for, the
// exchanges that hold them with a window of context and their labels and numbers, the emphasis of the words, the line saying what a session is and the order it falls back
// in, what a row says it is doing, and how tall each row is as the selection moves. No Varnick, no database and no screen. One `error:` line a failed case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-blurb: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

// A session as the index keeps it: one prompt and the last reply after it, a position each (exchange 1 is the first prompt).
let prompts = [
    "we already have a project script pnpm desktop:staging, is there one for desktop:local development? does the electron shell need the api running first?",
    "ok run pnpm desktop:local and tell me why the window is blank, the console says net::ERR_CONNECTION_REFUSED",
    "thanks, now write the release notes",
    "does the notarize step need its own credentials file, or can desktop reuse the one from the web deploy?",
]
let replies = [
    "There is no local one yet. I would add `pnpm desktop:local` that points the shell at http://localhost:3000 and skips the updater; the staging script only sets HARBOR_ENV=staging. The shell does not start the API itself, so run `pnpm api` first.",
    "The shell loaded before the dev server was listening. I made desktop:local wait for port 3000 with wait-on, and it now opens with the sign-in screen.",
    "",
    "Reuse works: pnpm desktop reads the same keychain item.",
]

// MARK: The words searched for

expect("words are lowercased and split on spaces", SessionBlurb.terms("PNPM  Desktop") == ["pnpm", "desktop"])
expect("punctuation at a word's edge goes, inside stays", SessionBlurb.terms("(pnpm), desktop:local?") == ["pnpm", "desktop:local"])
expect("a one letter word is left out", SessionBlurb.terms("a pnpm i") == ["pnpm"])
expect("a word typed twice counts once", SessionBlurb.terms("pnpm PNPM desktop") == ["pnpm", "desktop"])
expect("nothing typed, no words", SessionBlurb.terms("   ").isEmpty)
let long = SessionBlurb.terms("we need to fix the login redirect loop on the callback for staging before friday")
expect("a long message keeps its longest words at most eight, in the order typed",
       long == ["need", "login", "redirect", "loop", "callback", "staging", "before", "friday"], "\(long)")
expect("one or two words need one, four need two", SessionBlurb.needed(for: ["a1"]) == 1 && SessionBlurb.needed(for: ["a1", "b2"]) == 1
       && SessionBlurb.needed(for: ["a1", "b2", "c3", "d4"]) == 2)

// MARK: The exchanges that hold them

let found = SessionBlurb.hits(prompts: prompts, replies: replies, terms: ["pnpm", "desktop"])
expect("the best three are shown and the rest counted", found.hits.count == 3 && found.total == 6, "\(found.hits.count) of \(found.total)")
expect("most words first: the prompt that holds both leads", found.hits.first.map { $0.exchange == 1 && $0.speaker == .you && $0.score == 2 } == true,
       "\(found.hits.map { "\($0.speaker)#\($0.exchange):\($0.score)" })")
expect("then the earliest of the same score, Claude's reply after the prompt it answers",
       found.hits.map { "\($0.speaker.rawValue)#\($0.exchange)" } == ["you#1", "claude#1", "you#2"], "\(found.hits.map { "\($0.speaker.rawValue)#\($0.exchange)" })")
expect("the labels are you and Claude", found.hits[0].speaker.label == "you" && found.hits[1].speaker.label == "Claude")
let ranked = SessionBlurb.hits(prompts: ["pnpm only", "pnpm and desktop both"], replies: ["", ""], terms: ["pnpm", "desktop"])
expect("a later text with more of the words goes before an earlier one with fewer", ranked.hits.map(\.exchange) == [2, 1], "\(ranked.hits.map(\.exchange))")
expect("a reply a build did not keep is no hit", SessionBlurb.hits(prompts: ["pnpm"], replies: [], terms: ["pnpm"]).total == 1)
expect("an exchange with neither word is no hit", !found.hits.contains { $0.exchange == 3 })
expect("the words are found in any case", SessionBlurb.hits(prompts: ["Run PNPM now"], replies: [""], terms: ["pnpm"]).total == 1)
expect("the words are found inside a longer word", SessionBlurb.hits(prompts: ["the desktops are blank"], replies: [""], terms: ["desktop"]).total == 1)
expect("with four words a text needs two", SessionBlurb.hits(prompts: ["pnpm only", "pnpm and desktop"], replies: ["", ""], terms: ["pnpm", "desktop", "xyz", "abc"]).total == 1)
expect("no words, no hits", SessionBlurb.hits(prompts: prompts, replies: replies, terms: []) == SessionBlurb.Found())
expect("a limit of two shows two and still counts them all", SessionBlurb.hits(prompts: prompts, replies: replies, terms: ["pnpm", "desktop"], limit: 2).total == 6)
expect("a session no word is in has none", SessionBlurb.hits(prompts: prompts, replies: replies, terms: ["kubernetes"]) == SessionBlurb.Found())

var asked = 0
let stopped = SessionBlurb.hits(prompts: prompts, replies: replies, terms: ["pnpm", "desktop"], stop: { asked += 1; return asked > 1 })
expect("a scan told to stop gives what it has by then", stopped.total == 2 && asked == 2, "total \(stopped.total), asked \(asked)")

let far = String(repeating: "x ", count: SessionBlurb.scanTextLimit) + "pnpm"
expect("a word past the scanned part of a text is not found", SessionBlurb.hits(prompts: [far], replies: [""], terms: ["pnpm"]).total == 0)
let many = [String](repeating: "nothing here", count: SessionBlurb.scanExchangeLimit) + ["pnpm"]
expect("an exchange past the scanned count is not found", SessionBlurb.hits(prompts: many, replies: [], terms: ["pnpm"]).total == 0)

// MARK: Context around a hit

let lead = String(repeating: "alpha beta gamma ", count: 30)
let tail = String(repeating: " delta epsilon zeta", count: 30)
let windowed = SessionBlurb.window(lead + "pnpm desktop" + tail, terms: ["pnpm"], length: 120)
expect("a long text is cut to a window holding the word", windowed.contains("pnpm desktop"), windowed)
expect("the window is about the length asked, with its ellipses", windowed.count <= 120 + 4 && windowed.hasPrefix("… ") && windowed.hasSuffix(" …"), "\(windowed.count)")
expect("the window starts on a whole word", !windowed.dropFirst(2).hasPrefix("lpha") && !windowed.dropFirst(2).hasPrefix("eta") && !windowed.dropFirst(2).hasPrefix("amma"), windowed)
expect("a short text is whole, its whitespace collapsed", SessionBlurb.window("two\n\nlines   here", terms: ["two"], length: 120) == "two lines here")
expect("a word at the very start has no leading ellipsis", !SessionBlurb.window("pnpm " + tail, terms: ["pnpm"], length: 60).hasPrefix("…"))
expect("a word at the very end has no trailing ellipsis", !SessionBlurb.window(lead + "pnpm", terms: ["pnpm"], length: 60).hasSuffix("…"))
expect("a window's text is from the text", SessionBlurb.window(lead + "pnpm" + tail, terms: ["pnpm"], length: 60).contains("pnpm"))
let ctx = found.hits[1].text
expect("a hit carries context on both sides of the word", ctx.contains("pnpm desktop:local"), ctx)

// MARK: Emphasis

let segs = SessionBlurb.segments("Run pnpm Desktop:local then PNPM api", terms: ["pnpm", "desktop"])
expect("the words are marked in any case and the text is whole", segs.map(\.text).joined() == "Run pnpm Desktop:local then PNPM api")
expect("each word is its own marked piece", segs.filter(\.isMatch).map(\.text) == ["pnpm", "Desktop", "PNPM"], "\(segs.filter(\.isMatch).map(\.text))")
expect("what is between is not marked", segs.filter { !$0.isMatch }.map(\.text) == ["Run ", " ", ":local then ", " api"], "\(segs.filter { !$0.isMatch }.map(\.text))")
expect("the longer word is marked where two overlap", SessionBlurb.segments("desktop", terms: ["desk", "desktop"]).map(\.text) == ["desktop"])
expect("no words, the text unmarked", SessionBlurb.segments("plain", terms: []) == [SessionBlurb.Segment(text: "plain", isMatch: false)])
expect("no text, no pieces", SessionBlurb.segments("", terms: ["a1"]).isEmpty)

// MARK: What the session is

expect("the newest block's summary leads", SessionBlurb.summary(block: "Fixing the arm64 build", claudeTitle: "Build", firstPrompt: "pnpm desktop build fails",
                                                                    shownTitle: "Ledger import") == "Fixing the arm64 build")
expect("without one, Claude Code's own title", SessionBlurb.summary(block: nil, claudeTitle: "Fix arm64 codesign", firstPrompt: "pnpm desktop build fails",
                                                                      shownTitle: "Ledger import") == "Fix arm64 codesign")
expect("without either, the first prompt's first line", SessionBlurb.summary(block: nil, claudeTitle: nil, firstPrompt: "\n pnpm desktop build fails\nhere is the log",
                                                                              shownTitle: "Ledger import") == "pnpm desktop build fails")
expect("an empty block summary and an empty title fall through", SessionBlurb.summary(block: "  ", claudeTitle: "", firstPrompt: "first", shownTitle: "t") == "first")
expect("a candidate the row already shows as its title is skipped, in any case",
       SessionBlurb.summary(block: nil, claudeTitle: "fix  ARM64 codesign", firstPrompt: "pnpm desktop build", shownTitle: "Fix arm64 codesign") == "pnpm desktop build")
expect("when every candidate is the title or empty, none", SessionBlurb.summary(block: nil, claudeTitle: "Harbor", firstPrompt: "harbor", shownTitle: "Harbor") == nil)
expect("nothing known, none", SessionBlurb.summary(block: nil, claudeTitle: nil, firstPrompt: nil, shownTitle: "x") == nil)
expect("a long first line is cut", (SessionBlurb.summary(block: nil, claudeTitle: nil, firstPrompt: String(repeating: "word ", count: 80), shownTitle: "x")?.count ?? 0)
       <= SessionBlurb.firstLineLimit + 1)
expect("a summary's whitespace is collapsed", SessionBlurb.summary(block: "two\n lines", claudeTitle: nil, firstPrompt: nil, shownTitle: "x") == "two lines")
expect("the newest block with a summary is the one used",
       SessionBlurb.newestSummary([(0, "first"), (2, "third"), (1, "second"), (3, "")]) == "third")
expect("no blocks, no summary", SessionBlurb.newestSummary([]) == nil)

// MARK: What it is doing

expect("a running turn is Working", SessionBlurb.state(turn: .working, standing: "Open") == "Working" && SessionBlurb.state(turn: .background, standing: nil) == "Working")
expect("a finished turn is Waiting", SessionBlurb.state(turn: .waiting, standing: "Open") == "Waiting")
expect("a question, plan, permission or input is Needs you", [Turn.question, .plan, .permission, .input].allSatisfy { SessionBlurb.state(turn: $0, standing: nil) == "Needs you" })
expect("an error is Stopped", SessionBlurb.state(turn: .failed, standing: nil) == "Stopped")
expect("with no pane, where its tab stands", SessionBlurb.state(turn: nil, standing: "Closed") == "Closed")
expect("with neither, nothing", SessionBlurb.state(turn: nil, standing: nil) == nil)

// MARK: Row heights

let sum = "Adding a local-development script for the desktop shell, then finding out why its window opens blank against localhost."
let hitsOf3 = SessionBlurb.hits(prompts: prompts, replies: replies, terms: ["pnpm", "desktop"]).hits
expect("a closed row with a summary is a line taller than one without", SessionRowLayout.closed(summary: true) - SessionRowLayout.closed(summary: false) == SessionRowLayout.gap + SessionRowLayout.textLine)
expect("an open row is taller than a closed one", SessionRowLayout.open(summary: sum, hits: hitsOf3) > SessionRowLayout.closed(summary: true))
expect("an open row with more hits is taller", SessionRowLayout.open(summary: sum, hits: hitsOf3) > SessionRowLayout.open(summary: sum, hits: Array(hitsOf3.prefix(1))))
expect("an open row with no hits keeps its match line, and is no shorter than a closed one",
       SessionRowLayout.open(summary: sum, hits: []) > SessionRowLayout.closed(summary: true))
expect("a text's lines are counted from its length, one to the limit", SessionRowLayout.lines("", limit: 3) == 1 && SessionRowLayout.lines(String(repeating: "x", count: 101), limit: 3) == 2
       && SessionRowLayout.lines(String(repeating: "x", count: 900), limit: 3) == 3)
let sixRows: [SessionRowLayout.Row] = (0..<6).map { _ in .session(summary: sum, hits: hitsOf3) }
let moved0 = SessionRowLayout.heights(sixRows, selected: 0), moved3 = SessionRowLayout.heights(sixRows, selected: 3)
expect("only the selected row is open", moved0.filter { $0 > SessionRowLayout.closed(summary: true) }.count == 1 && moved0[0] > moved0[1])
expect("moving the selection moves the open row", moved3[3] == moved0[0] && moved3[0] == moved0[1])
expect("with none selected every row is closed", Set(SessionRowLayout.heights(sixRows, selected: nil)) == [SessionRowLayout.closed(summary: true)])
expect("a fixed row keeps its height whatever is selected", SessionRowLayout.heights([.fixed(30), .session(summary: nil, hits: hitsOf3)], selected: 0)[0] == 30)
expect("about six results fit: five closed and one open fit the list's cap, with a line or so spare",
       moved0.reduce(0, +) <= SessionRowLayout.listMax + 2 * SessionRowLayout.textLine, "\(moved0.reduce(0, +)) of \(SessionRowLayout.listMax)")
expect("a short list is as tall as its rows", SessionRowLayout.listHeight([30, 65]) == 95)
expect("a long list stops at the cap", SessionRowLayout.listHeight([300, 300, 300]) == SessionRowLayout.listMax)

print("check-blurb: \(cases) cases, \(failures) failed")
exit(failures == 0 ? 0 : 1)
