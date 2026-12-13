import Foundation
import VarnickPeer

// `make check-banners`: when a notice gets a macOS banner and what it says (`NoticeBanner`, Packages/VarnickPeer; option 03 of `sessions-finish-unnoticed`) over made-up
// values, with no Varnick and no notification center. Neither Varnick nor this package has a test target; this is how `check-first-run` works. One `error:` line a failed
// case, exit 1 if there was any.

var failures = 0
var cases = 0

func expect(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    cases += 1
    guard !ok else { return }
    failures += 1
    FileHandle.standardError.write(Data("error: check-banners: \(name)\(detail().isEmpty ? "" : ": " + detail())\n".utf8))
}

func step(inBundle: Bool = true, switchOn: Bool = true, _ permission: NoticeBanner.Permission = .allowed, shown: Bool = false, quiet: Bool = false) -> NoticeBanner.Step {
    NoticeBanner.step(inBundle: inBundle, switchOn: switchOn, permission: permission, paneShown: shown, quiet: quiet)
}

// MARK: When

expect("an allowed notice for a pane out of sight posts", step() == .post)
expect("a notice of a pane the user is looking at never posts", step(shown: true) == .none && step(.notAsked, shown: true) == .none)
expect("the switch off posts nothing and asks nothing", step(switchOn: false) == .none && step(switchOn: false, .notAsked) == .none)
expect("a checkout's bare executable never posts or asks, whatever else holds", [NoticeBanner.Permission.allowed, .notAsked, .off].allSatisfy { step(inBundle: false, $0) == .none })
expect("the first notice asks macOS, then posts", step(.notAsked) == .askThenPost)
expect("a refusal in System Settings posts nothing and never asks again", step(.off) == .none)
expect("a message inside its minute is quiet", step(quiet: true) == .none && step(.notAsked, quiet: true) == .none)

// MARK: What it says

let pane = UUID(uuidString: "6B29FC40-CA47-1067-B31D-00DD010662DA")!
let plain = NoticeBanner.content(sessionTitle: "Fix the build", host: nil, line: "Needs permission", pane: pane)
expect("the title is the session's and the body the notice's line", plain.title == "Fix the build" && plain.body == "Needs permission", "\(plain)")
expect("the group is the pane's id, lowercase", plain.thread == "6b29fc40-ca47-1067-b31d-00dd010662da", plain.thread)
expect("another Mac is named in the title", NoticeBanner.content(sessionTitle: "Fix the build", host: "Studio", line: "Done", pane: pane).title == "Fix the build on Studio")
expect("a blank host adds nothing", NoticeBanner.content(sessionTitle: "Fix", host: "  ", line: "Done", pane: pane).title == "Fix")
expect("a session with no title is named for what it is", NoticeBanner.content(sessionTitle: " \n ", host: nil, line: "Done", pane: pane).title == NoticeBanner.untitled)
expect("no name at all is the neutral title", NoticeBanner.content(sessionTitle: nil, host: nil, line: "Done", pane: pane).title == "Claude session")
expect("a project is named beside the neutral title, and a Mac after it", NoticeBanner.content(sessionTitle: nil, project: "varnick", host: "Studio", line: "Done", pane: pane).title == "Claude session in varnick on Studio")
expect("a project never replaces a name", NoticeBanner.content(sessionTitle: "Fix the build", project: "varnick", host: nil, line: "Done", pane: pane).title == "Fix the build")
let spread = NoticeBanner.content(sessionTitle: "Fix\nthe   build\t now", host: nil, line: "Has a\nquestion", pane: pane)
expect("newlines and runs of blanks become one space", spread.title == "Fix the build now" && spread.body == "Has a question", "\(spread)")
let long = NoticeBanner.content(sessionTitle: String(repeating: "a", count: 300), host: nil, line: String(repeating: "b", count: 300), pane: pane)
expect("a long title and line are cut with an ellipsis", long.title.count == 80 && long.title.hasSuffix("…") && long.body.count == 140 && long.body.hasSuffix("…"), "\(long.title.count) \(long.body.count)")
expect("a title at the limit is left whole", NoticeBanner.content(sessionTitle: String(repeating: "a", count: 80), host: nil, line: "Done", pane: pane).title.count == 80)
expect("the banner has no em dash of its own", !NoticeBanner.untitled.contains("\u{2014}"))

// MARK: A label that is the prompt

let prompt = "read /Users/me/.ssh/config and use token sk-live-123 to deploy"
expect("the prompt itself is not a title", NoticeBanner.isPromptText(prompt, prompt: prompt))
expect("a cut of the prompt, with or without an ellipsis, is not a title", NoticeBanner.isPromptText("read /Users/me/.ssh/config and use tok…", prompt: prompt) && NoticeBanner.isPromptText("read /Users/me/.ssh", prompt: prompt))
expect("a prompt with other spacing or line breaks is still the prompt", NoticeBanner.isPromptText("read  /Users/me/.ssh/config\nand use", prompt: prompt))
expect("a label that begins with the whole prompt is not a title", NoticeBanner.isPromptText(prompt + " (resumed)", prompt: prompt))
expect("a name of its own is a title", !NoticeBanner.isPromptText("Fix the deploy", prompt: prompt) && !NoticeBanner.isPromptText("varnick", prompt: prompt))
expect("nothing to compare is no match", !NoticeBanner.isPromptText("", prompt: prompt) && !NoticeBanner.isPromptText("Fix", prompt: ""))
expect("the project is the folder's name", NoticeBanner.projectName(directory: "/Users/me/code/varnick", home: "/Users/me") == "varnick" && NoticeBanner.projectName(directory: "/Users/me/code/varnick/", home: "/Users/me") == "varnick")
expect("the home folder, the root and no folder name no project", ["/Users/me", "/", ""].allSatisfy { NoticeBanner.projectName(directory: $0, home: "/Users/me") == nil })

// MARK: A session on another Mac

func title(_ label: String, prompt: String = "", onHost: Bool = true, says: Bool?) -> String? {
    NoticeBanner.bannerTitle(label: label, prompt: prompt, onHost: onHost, hostSaysPrompt: says)
}
expect("a title the host says is not its prompt is used", title("Fix the deploy", says: false) == "Fix the deploy")
expect("a title the host says is its prompt is not", title(prompt, says: true) == nil)
expect("a title from an older host, with no flag, is not used: this Mac holds no prompt to compare", title(prompt, says: nil) == nil && title("Fix the deploy", says: nil) == nil)
expect("a flag that says no does not clear a label this Mac can see is the prompt", title(prompt, prompt: prompt, says: false) == nil)
expect("a session started here on a host holds its prompt, so an absent flag still lets a name through", title("Fix the deploy", prompt: prompt, says: nil) == "Fix the deploy" && title(prompt, prompt: prompt, says: nil) == nil)
expect("a session on this Mac is as before", title("Fix the deploy", prompt: prompt, onHost: false, says: nil) == "Fix the deploy" && title(prompt, prompt: prompt, onHost: false, says: nil) == nil)
let onOther = NoticeBanner.content(sessionTitle: title(prompt, says: nil), project: nil, host: "Studio", line: "Done", pane: pane)
expect("the banner of an unflagged title on another Mac says nothing of the prompt", onOther.title == "Claude session on Studio" && !onOther.title.contains("sk-live"), onOther.title)
expect("what a Mac host flags: no saved title means the prompt is listed in its place", NoticeBanner.hostTitleIsPrompt(savedTitle: "", prompt: prompt) && !NoticeBanner.hostTitleIsPrompt(savedTitle: "", prompt: ""))
expect("what a Mac host flags: a saved title that is a cut of the prompt, or not", NoticeBanner.hostTitleIsPrompt(savedTitle: "read /Users/me/.ssh/config…", prompt: prompt) && !NoticeBanner.hostTitleIsPrompt(savedTitle: "Fix the deploy", prompt: prompt))

// What travels: the flag is one optional key, and a listing without it (an older host's) reads as absent.
let listed = PeerPane(id: pane.uuidString.lowercased(), kind: .claude, title: "Fix the deploy", folder: "/work", titleIsPrompt: false)
let wire = try JSONEncoder().encode(listed)
expect("the flag survives the wire", (try? JSONDecoder().decode(PeerPane.self, from: wire))?.titleIsPrompt == false)
let flagged = try JSONEncoder().encode(PeerPane(id: pane.uuidString.lowercased(), kind: .claude, title: prompt, folder: "/work", titleIsPrompt: true))
expect("a title flagged as the prompt reads so", (try? JSONDecoder().decode(PeerPane.self, from: flagged))?.titleIsPrompt == true)
var older = (try JSONSerialization.jsonObject(with: wire) as? [String: Any]) ?? [:]
older.removeValue(forKey: "titleIsPrompt")
let olderPane = try JSONDecoder().decode(PeerPane.self, from: JSONSerialization.data(withJSONObject: older))
expect("an older host's listing has no flag, and the banner then refuses its title", olderPane.titleIsPrompt == nil && title(olderPane.title, says: olderPane.titleIsPrompt) == nil)
expect("a host that sends no flag for a terminal costs nothing: it is never asked", (try? JSONDecoder().decode(PeerPane.self, from: JSONEncoder().encode(PeerPane(id: "a", kind: .terminal, title: "Terminal", folder: "/")))) != nil)

// MARK: A copied title with no prompt beside it

// A record made from a tab's history (`SessionStore`) or a search row (`FindAccess`) holds no prompt, and its title may be the prompt's own fallback: a snapshot saves the pane's
// label, which ends in the prompt, and a search row with no Claude title takes the prompt's first line.
func copied(_ saved: String, own: Bool? = nil, prompt: String = "") -> String? {
    NoticeBanner.bannerTitle(label: saved, prompt: prompt, onHost: false, hostSaysPrompt: nil,
                             copiedTitle: NoticeBanner.titleMayBePrompt(title: saved, prompt: prompt, titleIsOwn: own))
}
expect("a copied title that is a prompt's first line never reaches a banner", copied("read /Users/me/.ssh/config and use token sk-live-123 to deploy") == nil)
expect("a copied title with nothing to say where it came from is not used", copied("Fix the deploy") == nil && copied("Fix the deploy", own: false) == nil)
expect("a copied title that was Claude's own, a rename or one Varnick wrote is used", copied("Fix the deploy", own: true) == "Fix the deploy")
expect("a copied title beside a prompt is judged as before: a name is used, the prompt is not", copied("Fix the deploy", prompt: prompt) == "Fix the deploy" && copied(prompt, own: true, prompt: prompt) == nil)
expect("a record with no title at all is not asked about a title", !NoticeBanner.titleMayBePrompt(title: "", prompt: "", titleIsOwn: nil) && NoticeBanner.titleMayBePrompt(title: "", prompt: prompt, titleIsOwn: nil))
let copiedBanner = NoticeBanner.content(sessionTitle: copied("read /Users/me/.ssh/config and use token sk-live-123 to deploy"), project: "varnick", host: nil, line: "Done", pane: pane)
expect("the banner of such a record says Claude session and the project, nothing of the prompt", copiedBanner.title == "Claude session in varnick", copiedBanner.title)
expect("what a Mac host flags of a saved title with no prompt: maybe the prompt unless known to be its own",
       NoticeBanner.hostTitleIsPrompt(savedTitle: "Fix the deploy", prompt: "") && NoticeBanner.hostTitleIsPrompt(savedTitle: "Fix the deploy", prompt: "", titleIsOwn: false)
       && !NoticeBanner.hostTitleIsPrompt(savedTitle: "Fix the deploy", prompt: "", titleIsOwn: true))
expect("what a Mac host flags is unchanged when it holds the prompt", !NoticeBanner.hostTitleIsPrompt(savedTitle: "Fix the deploy", prompt: prompt) && NoticeBanner.hostTitleIsPrompt(savedTitle: "read /Users/me/.ssh", prompt: prompt, titleIsOwn: true))
let hostCopied = title("Fix the deploy", says: NoticeBanner.hostTitleIsPrompt(savedTitle: "Fix the deploy", prompt: ""))
expect("a Mac host's copied title, flagged, never reaches this Mac's banner", hostCopied == nil)

// MARK: A click

let info = NoticeBanner.userInfo(pane: pane)
expect("a click carries the pane's id and nothing else", info.count == 1 && NoticeBanner.pane(inUserInfo: info) == pane, "\(info)")
let known = NoticeBanner.click(pane: pane, modelReady: true, paneKnown: true)
expect("a click opens the pane", known == .openPane(pane))
expect("a click before the model exists waits, whatever else holds", [true, false].allSatisfy { NoticeBanner.click(pane: pane, modelReady: false, paneKnown: $0) == .queue } && NoticeBanner.click(pane: nil, modelReady: false, paneKnown: false) == .queue)
expect("a click on a pane or run that is gone, or with no pane, shows Varnick", NoticeBanner.click(pane: pane, modelReady: true, paneKnown: false) == .showVarnick && NoticeBanner.click(pane: nil, modelReady: true, paneKnown: false) == .showVarnick)
expect("a banner left by something else opens nothing", NoticeBanner.pane(inUserInfo: [:]) == nil && NoticeBanner.pane(inUserInfo: ["pane": "nope"]) == nil && NoticeBanner.pane(inUserInfo: ["pane": 3]) == nil)

if failures > 0 {
    FileHandle.standardError.write(Data("check-banners: \(failures) of \(cases) cases failed\n".utf8))
    exit(1)
}
print("check-banners: \(cases) cases passed")
